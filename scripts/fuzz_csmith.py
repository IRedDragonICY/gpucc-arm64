#!/usr/bin/env python3
"""
Phase 2 Differential Fuzzing Pipeline: Csmith + Clang UBSan/ASan Golden Reference + cvise Reducer.

Validates a target C99 compiler (gcc, clang, gpucc, gpucc-client) against a strict
UB-free golden reference (clang -std=c99 -O1 -fsanitize=undefined,address -fno-sanitize-recover=all)
and optionally reduces failures into minimal, strictly valid ISO C99 reproducers via cvise.
"""

import argparse
import concurrent.futures
import glob
import json
import os
import queue
import re
import shlex
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import threading
import time
from collections import Counter
from pathlib import Path
from typing import Dict, List, Optional, Tuple

ROOT = Path(__file__).resolve().parent.parent
CHECKSUM_RE = re.compile(r"checksum\s*=\s*([0-9A-Fa-f]+)")

# Benign stylistic warnings that raw Csmith 2.3.0 programs commonly trigger under -Wall -Wextra -pedantic-errors
# without involving invalid C syntax or undefined behavior.
# We NEVER suppress UB or type-safety errors (implicit-int, implicit-function-declaration,
# return-type, uninitialized, int-conversion, incompatible-pointer-types, sequence-point, etc.).
ALLOWED_CSMITH_RELAX_WARNINGS = {
    "compare-distinct-pointer-types",
    "pointer-sign",
    "constant-logical-operand",
    "constant-conversion",
    "bitfield-constant-conversion",
    "bitwise-instead-of-logical",
    "bool-operation",
    "sign-compare",
    "ignored-qualifiers",
    "incompatible-pointer-types-discards-qualifiers",
    "parentheses",
    "address",
    "missing-field-initializers",
    "type-limits",
    "unused-parameter",
    "overflow",
    "dangling-else",
    "logical-not-parentheses",
    "shift-negative-value",
    "literal-conversion",
    "implicit-const-int-float-conversion",
    "gnu-folding-constant",
}

MANDATORY_ERROR_FLAGS = [
    "-Werror=implicit-int",
    "-Werror=implicit-function-declaration",
    "-Werror=return-type",
    "-Werror=uninitialized",
    "-Werror=int-conversion",
    "-Werror=incompatible-pointer-types",
    "-Werror=sequence-point",
    "-Werror=array-bounds",
    "-Werror=division-by-zero",
    "-Werror=shift-count-overflow",
    "-Werror=shift-count-negative",
    "-Werror=strict-prototypes",
]


def detect_csmith_include(explicit: Optional[str] = None) -> str:
    """Auto-detect the Csmith runtime header directory containing csmith.h."""
    candidates: List[str] = []
    if explicit:
        candidates.append(explicit)
    candidates.extend(sorted(glob.glob("/usr/include/csmith*")))
    candidates.extend(sorted(glob.glob("/usr/local/include/csmith*")))

    for cand in candidates:
        if os.path.isfile(os.path.join(cand, "csmith.h")):
            return cand

    for pkg in ("libcsmith-dev", "csmith"):
        try:
            rc_p, out_p, _, to_p, _ = run_cmd(["dpkg", "-L", pkg], timeout=5)
            if not to_p and rc_p == 0:
                for line in out_p.splitlines():
                    if line.strip().endswith("/csmith.h") and os.path.isfile(line.strip()):
                        return os.path.dirname(line.strip())
        except Exception:
            pass

    raise RuntimeError(
        "Could not locate csmith.h. Install libcsmith-dev or pass --csmith-inc <dir>."
    )


def run_cmd(
    cmd: List[str],
    timeout: float,
    env: Optional[Dict[str, str]] = None,
    cwd: Optional[str] = None,
) -> Tuple[int, str, str, bool, float]:
    """Run a subprocess in its own process group and SIGKILL the whole group on timeout."""
    t0 = time.perf_counter()
    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        cwd=cwd,
        env=env,
        start_new_session=True,
    )
    timed_out = False
    try:
        out_b, err_b = proc.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        timed_out = True
        try:
            os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
        except ProcessLookupError:
            pass
        try:
            out_b, err_b = proc.communicate(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()
            out_b, err_b = b"", b""
    elapsed = time.perf_counter() - t0
    stdout = out_b.decode("utf-8", errors="replace") if out_b else ""
    stderr = err_b.decode("utf-8", errors="replace") if err_b else ""
    rc = -9 if timed_out else proc.returncode
    return rc, stdout, stderr, timed_out, elapsed


def parse_checksum(text: str) -> Optional[str]:
    m = CHECKSUM_RE.search(text)
    return m.group(1).upper() if m else None


def default_compiler_bin(compiler: str) -> str:
    if compiler == "gcc":
        return shutil.which("gcc") or "gcc"
    if compiler == "clang":
        return shutil.which("clang") or "clang"
    if compiler in ("gpucc", "gpucc-client"):
        local = ROOT / "build" / compiler
        if local.exists():
            return str(local)
        fallback = Path("/root/gpucc/build") / compiler
        if fallback.exists():
            return str(fallback)
        return str(local)
    raise ValueError(f"Unknown compiler: {compiler}")


def normalize_opt_flag(raw: str) -> str:
    s = raw.strip()
    if not s:
        raise ValueError("Empty optimization level")
    if s.startswith("-O"):
        lvl = s[2:]
    elif s.startswith("O") or s.startswith("o"):
        lvl = s[1:]
    elif s in ("0", "1", "2", "3", "s", "g", "z", "fast"):
        lvl = s
    else:
        raise ValueError(f"Invalid optimization level '{raw}'")
    if lvl not in ("0", "1", "2", "3", "s", "g", "z", "fast"):
        raise ValueError(f"Unsupported optimization level '{raw}'")
    return f"-O{lvl}"


def parse_opt_levels_csv(csv_str: str) -> List[str]:
    if not csv_str or not csv_str.strip():
        return []
    out: List[str] = []
    for part in csv_str.split(","):
        p = part.strip()
        if not p:
            continue
        fl = normalize_opt_flag(p)
        if fl not in out:
            out.append(fl)
    return out


def split_failure_category(cat_str: str) -> Tuple[str, Optional[str]]:
    """Parse e.g. 'WRONG_CHECKSUM@-O2' or 'VERIFY_FAIL@-O3' -> ('CHECKSUM_MISMATCH', '-O2')."""
    opt_fl: Optional[str] = None
    base = cat_str.strip()
    if "@" in base:
        base, raw_opt = base.split("@", 1)
        opt_fl = normalize_opt_flag(raw_opt)
    if base == "WRONG_CHECKSUM":
        base = "CHECKSUM_MISMATCH"
    valid = {
        "CHECKSUM_MISMATCH",
        "RUN_CRASH",
        "COMPILE_FAIL",
        "VERIFY_FAIL",
        "LINK_FAIL",
        "RUN_TIMEOUT",
        "COMPILE_TIMEOUT",
    }
    if base not in valid:
        raise ValueError(f"Unsupported failure category '{cat_str}'")
    return base, opt_fl


_GCC_LT14_CACHE: Dict[str, bool] = {}
_GCC_LT14_LOCK = threading.Lock()


def is_gcc_lt_14(gcc_bin: str = "gcc") -> bool:
    """Return True if gcc_bin is GCC < 14 (requires -std=c2x/-std=gnu2x instead of -std=c23/-std=gnu23)."""
    with _GCC_LT14_LOCK:
        if gcc_bin in _GCC_LT14_CACHE:
            return _GCC_LT14_CACHE[gcc_bin]
    lt14 = False
    rc, out, _, _, _ = run_cmd([gcc_bin, "-dumpfullversion"], timeout=5)
    if rc == 0:
        m = re.match(r"^(\d+)", out.strip())
        if m:
            lt14 = int(m.group(1)) < 14
    else:
        prc, _, _, _, _ = run_cmd([gcc_bin, "-std=c23", "-x", "c", "-E", "/dev/null"], timeout=5)
        lt14 = prc != 0
    with _GCC_LT14_LOCK:
        _GCC_LT14_CACHE[gcc_bin] = lt14
    return lt14


def resolve_std_flag(std_name: str, compiler: str, compiler_bin: str = "gcc") -> str:
    """Return -std=<std>, translating c23/gnu23 -> c2x/gnu2x ONLY on gcc < 14."""
    s = std_name[5:] if std_name.startswith("-std=") else std_name
    if compiler == "gcc" and is_gcc_lt_14(compiler_bin):
        if s == "c23":
            return "-std=c2x"
        if s == "gnu23":
            return "-std=gnu2x"
    return f"-std={s}"


class TargetCompilerConfig:
    def __init__(
        self,
        compiler: str,
        compiler_bin: Optional[str],
        daemon_sock: Optional[str],
        verify: bool,
        compile_timeout: float,
        run_timeout: float,
        csmith_inc: str,
        daemons: int = 1,
        std: str = "c99",
        opt_levels: Optional[List[str]] = None,
    ):
        self.compiler = compiler
        self.compiler_bin = compiler_bin or default_compiler_bin(compiler)
        self.daemon_sock = daemon_sock
        self.daemons = max(1, min(2, int(daemons)))
        self.opt_levels: List[str] = list(opt_levels) if opt_levels else []
        self.verify = verify
        self.compile_timeout = compile_timeout
        self.run_timeout = run_timeout
        self.csmith_inc = csmith_inc
        self.std = std
        self.std_flag = resolve_std_flag(std, compiler, self.compiler_bin)
        self.supports_timeout_flag = False
        self.timeout_flag_equals = False
        self.supports_verify_flag = False

        self._lock = threading.Lock()
        self._worker_socks: Dict[int, str] = {}
        self._slot_locks: Dict[int, threading.Lock] = {
            slot: threading.Lock() for slot in range(self.daemons)
        }
        self._spawned_socks: List[str] = []

        if self.compiler in ("gpucc", "gpucc-client") and os.path.exists(self.compiler_bin):
            self._probe_gpucc_flags()

    def _probe_gpucc_flags(self) -> None:
        probe_bin = self.compiler_bin
        if self.compiler == "gpucc-client":
            gpucc_sibling = os.path.join(os.path.dirname(self.compiler_bin), "gpucc")
            if os.path.exists(gpucc_sibling):
                probe_bin = gpucc_sibling
        rc, out, err, _, _ = run_cmd([probe_bin, "--help"], timeout=5)
        help_text = out + "\n" + err
        if "--timeout-ms=" in help_text:
            self.supports_timeout_flag = True
            self.timeout_flag_equals = True
        elif "--timeout-ms" in help_text:
            self.supports_timeout_flag = True
            self.timeout_flag_equals = False
        if "--verify" in help_text:
            self.supports_verify_flag = True

    def get_sock_for_worker(self, worker_id: int) -> Optional[str]:
        if self.compiler != "gpucc-client":
            return None
        if self.daemon_sock:
            return self.daemon_sock
        slot = worker_id % self.daemons
        with self._lock:
            if slot not in self._worker_socks:
                sock = f"/tmp/gpucc_phase2_csmith_sock_{os.getpid()}_{slot}.sock"
                self._worker_socks[slot] = sock
                self._spawned_socks.append(sock)
            return self._worker_socks[slot]

    def get_slot_lock(self, worker_id: int) -> Optional[threading.Lock]:
        if self.compiler not in ("gpucc", "gpucc-client"):
            return None
        slot = 0 if self.daemon_sock else (worker_id % self.daemons)
        return self._slot_locks[slot]

    def prewarm_daemons(self, tmp_root: str) -> None:
        if self.compiler != "gpucc-client" or self.daemon_sock:
            return
        warm_dir = os.path.join(tmp_root, "_prewarm")
        os.makedirs(warm_dir, exist_ok=True)
        try:
            warm_c = os.path.join(warm_dir, "warm.c")
            with open(warm_c, "w", encoding="utf-8") as wf:
                wf.write("int main(void) { return 0; }\n")
            warm_timeout = max(30.0, self.compile_timeout)
            orig_to = self.compile_timeout
            self.compile_timeout = warm_timeout
            try:
                for slot in range(self.daemons):
                    warm_o = os.path.join(warm_dir, f"warm_{slot}.o")
                    w_cmd, w_env = self.build_compile_cmd(
                        warm_c, warm_o, worker_id=slot, extra_inc=warm_dir
                    )
                    run_cmd(w_cmd, timeout=warm_timeout + 5.0, env=w_env)
            finally:
                self.compile_timeout = orig_to
        finally:
            shutil.rmtree(warm_dir, ignore_errors=True)

    def build_compile_cmd(
        self,
        src_c: str,
        out_o: str,
        worker_id: int = 0,
        extra_inc: Optional[str] = None,
        opt_flag: Optional[str] = None,
    ) -> Tuple[List[str], Dict[str, str]]:
        inc = extra_inc or self.csmith_inc
        env = os.environ.copy()
        cc_opt = opt_flag or "-O2"
        if self.compiler == "gcc":
            cmd = [self.compiler_bin, self.std_flag, cc_opt, "-w", f"-I{inc}", "-c", src_c, "-o", out_o]
            return cmd, env
        if self.compiler == "clang":
            cmd = [self.compiler_bin, self.std_flag, cc_opt, "-w", f"-I{inc}", "-c", src_c, "-o", out_o]
            return cmd, env
        # gpucc / gpucc-client
        timeout_ms = max(1000, int(self.compile_timeout * 1000))
        env["GPUCC_TIMEOUT_MS"] = str(timeout_ms)
        cmd = [self.compiler_bin]
        if self.compiler == "gpucc-client":
            sock = self.get_sock_for_worker(worker_id)
            if sock:
                cmd += ["--daemon-sock", sock]
        if self.verify and self.supports_verify_flag:
            cmd.append("--verify")
        elif self.verify:
            cmd.append("--verify")
        if self.supports_timeout_flag:
            if self.timeout_flag_equals:
                cmd.append(f"--timeout-ms={timeout_ms}")
            else:
                cmd += ["--timeout-ms", str(timeout_ms)]
        cmd.append(self.std_flag)
        if opt_flag:
            cmd.append(opt_flag)
        cmd += ["-c", f"-I{inc}", src_c, "-o", out_o]
        return cmd, env

    def build_link_cmd(self, obj_o: str, out_bin: str) -> List[str]:
        linker = "clang" if self.compiler == "clang" else "gcc"
        return [linker, obj_o, "-o", out_bin, "-lm"]

    def cleanup_daemons(self) -> None:
        if self.compiler != "gpucc-client":
            return
        with self._lock:
            socks = list(self._spawned_socks)
            self._spawned_socks.clear()
            self._worker_socks.clear()
        for sock in socks:
            try:
                run_cmd([self.compiler_bin, "--daemon-stop", "--daemon-sock", sock], timeout=5)
            except Exception:
                pass
            for sp in (sock, f"{sock}.lock"):
                if os.path.exists(sp):
                    try:
                        os.unlink(sp)
                    except OSError:
                        pass


def run_clang_golden(
    src_c: str,
    ref_bin: str,
    csmith_inc: str,
    compile_timeout: float,
    run_timeout: float,
    std: str = "c99",
) -> Tuple[bool, str, str, Optional[str]]:
    """
    Compile and execute with Clang UBSan+ASan golden reference.
    Returns (ok, reason, stdout, checksum).
    """
    clang_std_flag = resolve_std_flag(std, "clang", "clang")
    compile_cmd = [
        "clang",
        clang_std_flag,
        "-O1",
        "-fsanitize=undefined,address",
        "-fno-sanitize-recover=all",
        "-w",
        f"-I{csmith_inc}",
        src_c,
        "-o",
        ref_bin,
    ]
    rc, _, err, timed_out, _ = run_cmd(compile_cmd, timeout=compile_timeout)
    if timed_out:
        return False, "ref_compile_timeout", "", None
    if rc != 0:
        return False, f"ref_compile_fail(rc={rc}): {err[:200]}", "", None

    env = os.environ.copy()
    env["ASAN_OPTIONS"] = "detect_leaks=0:abort_on_error=1:exitcode=77"
    env["UBSAN_OPTIONS"] = "halt_on_error=1:print_stacktrace=0:exitcode=78"
    rc, out, err, timed_out, _ = run_cmd([ref_bin], timeout=run_timeout, env=env)
    if timed_out:
        return False, "ref_run_timeout", out, None
    if rc != 0:
        return False, f"ref_run_ub_or_crash(rc={rc}): {err[:200]}", out, None
    if "runtime error:" in err or "AddressSanitizer" in err or "UndefinedBehaviorSanitizer" in err:
        return False, f"ref_sanitizer_hit: {err[:200]}", out, None
    csum = parse_checksum(out)
    if csum is None:
        return False, "ref_no_checksum", out, None
    return True, "ok", out, csum


def evaluate_target(
    src_c: str,
    work_dir: str,
    target_cfg: TargetCompilerConfig,
    golden_stdout: str,
    golden_checksum: Optional[str],
    worker_id: int = 0,
    opt_flag: Optional[str] = None,
) -> Dict:
    obj_o = os.path.join(work_dir, "target.o")
    out_bin = os.path.join(work_dir, "target.bin")

    compile_cmd, compile_env = target_cfg.build_compile_cmd(
        src_c, obj_o, worker_id=worker_id, opt_flag=opt_flag
    )
    slot_lock = target_cfg.get_slot_lock(worker_id)
    if slot_lock is not None:
        with slot_lock:
            rc, c_out, c_err, timed_out, c_dt = run_cmd(
                compile_cmd, timeout=target_cfg.compile_timeout + 3.0, env=compile_env
            )
    else:
        rc, c_out, c_err, timed_out, c_dt = run_cmd(
            compile_cmd, timeout=target_cfg.compile_timeout, env=compile_env
        )
    if rc == 124 and target_cfg.compiler in ("gpucc", "gpucc-client"):
        timed_out = True
    if timed_out:
        return {
            "status": "COMPILE_TIMEOUT",
            "compile_s": round(c_dt, 4),
            "compile_cmd": compile_cmd,
            "detail": "Target compiler timed out",
        }
    if rc != 0 or not os.path.isfile(obj_o):
        detail = (c_err or c_out)[-600:]
        is_verify_fail = target_cfg.verify and bool(
            re.search(r"verify|verifier|invariant|brace mismatch|elf.*check", detail, re.IGNORECASE)
        )
        return {
            "status": "VERIFY_FAIL" if is_verify_fail else "COMPILE_FAIL",
            "compile_s": round(c_dt, 4),
            "compile_cmd": compile_cmd,
            "rc": rc,
            "detail": detail,
        }

    link_cmd = target_cfg.build_link_cmd(obj_o, out_bin)
    rc, l_out, l_err, timed_out, l_dt = run_cmd(link_cmd, timeout=target_cfg.compile_timeout)
    if timed_out or rc != 0 or not os.path.isfile(out_bin):
        return {
            "status": "LINK_FAIL",
            "compile_s": round(c_dt, 4),
            "link_s": round(l_dt, 4),
            "compile_cmd": compile_cmd,
            "link_cmd": link_cmd,
            "rc": rc,
            "detail": (l_err or l_out)[-600:],
        }

    rc, r_out, r_err, timed_out, r_dt = run_cmd([out_bin], timeout=target_cfg.run_timeout)
    if timed_out:
        return {
            "status": "RUN_TIMEOUT",
            "compile_s": round(c_dt, 4),
            "run_s": round(r_dt, 4),
            "compile_cmd": compile_cmd,
            "detail": "Target executable timed out",
        }
    if rc != 0:
        return {
            "status": "RUN_CRASH",
            "compile_s": round(c_dt, 4),
            "run_s": round(r_dt, 4),
            "compile_cmd": compile_cmd,
            "rc": rc,
            "detail": (r_err or r_out)[-600:],
        }

    target_csum = parse_checksum(r_out)
    if golden_checksum is not None:
        if target_csum != golden_checksum:
            return {
                "status": "CHECKSUM_MISMATCH",
                "compile_s": round(c_dt, 4),
                "run_s": round(r_dt, 4),
                "compile_cmd": compile_cmd,
                "golden_checksum": golden_checksum,
                "target_checksum": target_csum,
                "golden_stdout": golden_stdout.strip(),
                "target_stdout": r_out.strip(),
                "detail": f"Expected checksum={golden_checksum}, got {target_csum}",
            }
    elif r_out != golden_stdout:
        return {
            "status": "CHECKSUM_MISMATCH",
            "compile_s": round(c_dt, 4),
            "run_s": round(r_dt, 4),
            "compile_cmd": compile_cmd,
            "golden_stdout": golden_stdout.strip(),
            "target_stdout": r_out.strip(),
            "detail": "Stdout mismatch vs golden reference",
        }

    return {
        "status": "PASS",
        "compile_s": round(c_dt, 4),
        "run_s": round(r_dt, 4),
        "golden_checksum": golden_checksum,
        "target_checksum": target_csum,
    }


def evaluate_target_matrix(
    src_c: str,
    work_dir: str,
    target_cfg: TargetCompilerConfig,
    golden_stdout: str,
    golden_checksum: Optional[str],
    worker_id: int = 0,
) -> Dict:
    """Evaluate single mode (when opt_levels is empty) or full --opt-levels matrix."""
    if not target_cfg.opt_levels:
        return evaluate_target(
            src_c, work_dir, target_cfg, golden_stdout, golden_checksum, worker_id=worker_id
        )

    per_opt: Dict[str, Dict] = {}
    total_compile_s = 0.0
    total_run_s = 0.0

    for opt_fl in target_cfg.opt_levels:
        sub_dir = os.path.join(work_dir, f"opt_{opt_fl[1:]}")
        os.makedirs(sub_dir, exist_ok=True)
        r = evaluate_target(
            src_c,
            sub_dir,
            target_cfg,
            golden_stdout,
            golden_checksum,
            worker_id=worker_id,
            opt_flag=opt_fl,
        )
        per_opt[opt_fl] = r
        total_compile_s += float(r.get("compile_s", 0.0))
        total_run_s += float(r.get("run_s", 0.0))

    passing_opts = [fl for fl in target_cfg.opt_levels if per_opt[fl]["status"] == "PASS"]
    failing_opts = [fl for fl in target_cfg.opt_levels if per_opt[fl]["status"] != "PASS"]

    if not failing_opts:
        return {
            "status": "PASS",
            "compile_s": round(total_compile_s, 4),
            "run_s": round(total_run_s, 4),
            "golden_checksum": golden_checksum,
            "target_checksum": golden_checksum,
            "opt_levels": list(target_cfg.opt_levels),
            "per_opt_status": {fl: "PASS" for fl in target_cfg.opt_levels},
        }

    bad_opt = failing_opts[0]
    bad_res = per_opt[bad_opt]
    base_cat = bad_res["status"]
    label_cat = "WRONG_CHECKSUM" if base_cat == "CHECKSUM_MISMATCH" else base_cat
    tagged_status = f"{label_cat}@{bad_opt}"

    out: Dict = dict(bad_res)
    out.update(
        {
            "status": tagged_status,
            "base_category": base_cat,
            "failing_opt_level": bad_opt,
            "all_failing_opt_levels": failing_opts,
            "passing_opt_levels": passing_opts,
            "o0_passed": "-O0" in passing_opts,
            "opt_levels": list(target_cfg.opt_levels),
            "compile_s": round(total_compile_s, 4),
            "run_s": round(total_run_s, 4),
            "golden_checksum": golden_checksum,
            "per_opt_status": {fl: per_opt[fl]["status"] for fl in target_cfg.opt_levels},
            "per_opt": per_opt,
            "detail": f"[{bad_opt}] {bad_res.get('detail', '')}",
        }
    )
    return out


def run_seed(
    seed: int,
    csmith_flags: List[str],
    target_cfg: TargetCompilerConfig,
    tmp_root: str,
    out_dir: str,
    worker_id: int,
) -> Dict:
    seed_dir = os.path.join(tmp_root, f"seed_{seed}")
    os.makedirs(seed_dir, exist_ok=True)
    src_c = os.path.join(seed_dir, f"seed_{seed}.c")
    ref_bin = os.path.join(seed_dir, "ref.bin")

    try:
        # 1. Generate C code via csmith
        csmith_cmd = ["csmith", "--seed", str(seed)] + csmith_flags
        rc, c_src, c_err, timed_out, _ = run_cmd(csmith_cmd, timeout=max(10.0, target_cfg.compile_timeout))
        if timed_out or rc != 0 or not c_src.strip():
            return {"seed": seed, "status": "DISCARDED_REF", "reason": f"csmith_fail(rc={rc})"}
        with open(src_c, "w", encoding="utf-8") as f:
            f.write(c_src)

        # 2. Clang UBSan/ASan golden reference
        ok, reason, ref_out, golden_csum = run_clang_golden(
            src_c,
            ref_bin,
            target_cfg.csmith_inc,
            target_cfg.compile_timeout,
            target_cfg.run_timeout,
            std=target_cfg.std,
        )
        if not ok:
            return {"seed": seed, "status": "DISCARDED_REF", "reason": reason}

        # 3. Evaluate target compiler (single mode or multi-opt matrix)
        res = evaluate_target_matrix(
            src_c,
            seed_dir,
            target_cfg,
            ref_out,
            golden_csum,
            worker_id=worker_id,
        )
        res["seed"] = seed
        res["csmith_cmd"] = csmith_cmd

        if res["status"] != "PASS":
            os.makedirs(out_dir, exist_ok=True)
            saved_c = os.path.join(out_dir, f"seed_{seed}.c")
            saved_json = os.path.join(out_dir, f"seed_{seed}.json")
            shutil.copy2(src_c, saved_c)
            res["saved_c"] = saved_c
            with open(saved_json, "w", encoding="utf-8") as jf:
                json.dump(res, jf, indent=2)
        return res
    finally:
        shutil.rmtree(seed_dir, ignore_errors=True)


def compute_strict_syntax_flags(src_c: str, csmith_inc: str, std: str = "c99") -> List[str]:
    """
    Build the Clang Step-1 strict ISO C syntax & type-checking flags for cvise.
    Starts with the exact strict baseline:
      clang -std=<std> -Wall -Wextra -Werror -Wno-unused -Wno-self-assign
            -Wno-parentheses-equality -Wno-tautological-compare -pedantic-errors -fsyntax-only
    If the initial input is a raw Csmith file that triggers benign stylistic warnings
    (e.g., -Wpointer-sign or -Wcompare-distinct-pointer-types), selectively adds ONLY
    those allowlisted stylistic -Wno-<w> suppressions while keeping mandatory UB/syntax
    -Werror=... checks enabled.
    """
    clang_std_flag = resolve_std_flag(std, "clang", "clang")
    base = [
        clang_std_flag,
        "-Wall",
        "-Wextra",
        "-Werror",
        "-Wno-unused",
        "-Wno-self-assign",
        "-Wno-parentheses-equality",
        "-Wno-tautological-compare",
        "-pedantic-errors",
        "-fsyntax-only",
        "-isystem",
        csmith_inc,
    ]
    rc, _, err, _, _ = run_cmd(["clang"] + base + [src_c], timeout=15)
    if rc == 0:
        return base

    # Probe which warnings triggered on the original file
    probe_cmd = [
        "clang",
        clang_std_flag,
        "-Wall",
        "-Wextra",
        "-Wno-unused",
        "-Wno-self-assign",
        "-Wno-parentheses-equality",
        "-Wno-tautological-compare",
        "-pedantic-errors",
        "-fsyntax-only",
        "-isystem",
        csmith_inc,
        src_c,
    ]
    _, _, probe_err, _, _ = run_cmd(probe_cmd, timeout=15)
    found_warns = set()
    for m in re.findall(r"\[-W([^\]]+)\]", probe_err + "\n" + err):
        for part in m.split(","):
            part = part.strip()
            if part.startswith("-W"):
                part = part[2:]
            if part and part != "error":
                found_warns.add(part)

    relax_flags = []
    for w in sorted(found_warns):
        if w in ALLOWED_CSMITH_RELAX_WARNINGS:
            relax_flags.append(f"-Wno-{w}")

    candidate = base + relax_flags + MANDATORY_ERROR_FLAGS
    rc2, _, err2, _, _ = run_cmd(["clang"] + candidate + [src_c], timeout=15)
    if rc2 == 0:
        return candidate

    # If still failing solely due to -pedantic-errors on Csmith pointer-sign/distinct-ptr,
    # keep -Wall -Wextra -Werror + MANDATORY_ERROR_FLAGS without -pedantic-errors.
    fallback = [f for f in candidate if f != "-pedantic-errors"]
    rc3, _, err3, _, _ = run_cmd(["clang"] + fallback + [src_c], timeout=15)
    if rc3 == 0:
        return fallback

    raise RuntimeError(
        f"Original file {src_c} fails strict Clang ISO C99 validation and cannot be safely reduced:\n{err3[:800]}"
    )


def generate_interesting_script(
    script_path: str,
    target_filename: str,
    failure_category: str,
    syntax_flags: List[str],
    target_cfg: TargetCompilerConfig,
    failing_opt_flag: Optional[str] = None,
    require_o0_pass: bool = False,
) -> None:
    """
    Generate the 4-stage cvise interestingness script preventing invalid-C and UB reduction traps:
      1. Strict Clang ISO C99 syntax & type check (-fsyntax-only).
      2. Clang -std=c99 -O1 -fsanitize=undefined,address -fno-sanitize-recover=all compile + run (<1.5s), exit 0, non-empty stdout.
      3. GCC -std=c99 -O2 -w compile + run produces EXACT same stdout as Clang -O1 (eliminates eval-order differences).
      3.5. (When reducing an optimization-specific bug where -O0 passed) Target -O0 must STILL compile, run, and match Clang stdout!
      4. Target compiler (at failing_opt_flag if specified) reproduces the original failure category.
    """
    base_cat, parsed_opt = split_failure_category(failure_category)
    eff_opt = failing_opt_flag or parsed_opt

    q = shlex.quote
    syntax_cmd_str = " ".join(q(x) for x in (["clang"] + syntax_flags))
    csmith_inc_q = q(target_cfg.csmith_inc)
    compile_to = max(2, int(target_cfg.compile_timeout))
    run_to = max(1.5, float(target_cfg.run_timeout))
    clang_std_q = q(resolve_std_flag(target_cfg.std, "clang", "clang"))
    gcc_std_q = q(resolve_std_flag(target_cfg.std, "gcc", "gcc"))
    target_std_q = q(target_cfg.std_flag)

    def _build_bash_compile(out_obj_expr: str, opt_fl: Optional[str]) -> Tuple[str, str, str]:
        cc_opt = q(opt_fl) if opt_fl else "-O2"
        if target_cfg.compiler == "gcc":
            return (
                "",
                f"{q(target_cfg.compiler_bin)} {target_std_q} {cc_opt} -w -I{csmith_inc_q} -c \"$SRC\" -o {out_obj_expr}",
                "gcc",
            )
        if target_cfg.compiler == "clang":
            return (
                "",
                f"{q(target_cfg.compiler_bin)} {target_std_q} {cc_opt} -w -I{csmith_inc_q} -c \"$SRC\" -o {out_obj_expr}",
                "clang",
            )
        timeout_ms = max(1000, int(target_cfg.compile_timeout * 1000))
        ep = f"GPUCC_TIMEOUT_MS={timeout_ms} "
        parts = [q(target_cfg.compiler_bin)]
        if target_cfg.compiler == "gpucc-client" and target_cfg.daemon_sock:
            parts += ["--daemon-sock", q(target_cfg.daemon_sock)]
        if target_cfg.verify:
            parts.append("--verify")
        if target_cfg.supports_timeout_flag:
            if target_cfg.timeout_flag_equals:
                parts.append(f"--timeout-ms={timeout_ms}")
            else:
                parts += ["--timeout-ms", str(timeout_ms)]
        parts.append(target_std_q)
        if opt_fl:
            parts.append(q(opt_fl))
        parts += ["-c", f"-I{csmith_inc_q}", '"$SRC"', "-o", out_obj_expr]
        return ep, " ".join(parts), "gcc"

    env_prefix, target_compile, linker = _build_bash_compile('"$TMP/target.o"', eff_opt)

    step3_5 = ""
    if require_o0_pass and eff_opt != "-O0":
        ep_o0, cmd_o0, lnk_o0 = _build_bash_compile('"$TMP/target_o0.o"', "-O0")
        step3_5 = f"""
# Step 3.5: Target -O0 must continue to PASS and match golden stdout (pure {eff_opt} optimizer bug guard)
timeout -k 1 {compile_to} env {ep_o0}{cmd_o0} >/dev/null 2>&1 || exit 1
[ -f "$TMP/target_o0.o" ] || exit 1
timeout -k 1 {compile_to} {lnk_o0} "$TMP/target_o0.o" -o "$TMP/target_o0.bin" -lm >/dev/null 2>&1 || exit 1
timeout -k 1 {run_to} "$TMP/target_o0.bin" >"$TMP/target_o0.out" 2>/dev/null || exit 1
cmp -s "$TMP/clang.out" "$TMP/target_o0.out" || exit 1
"""

    failure_category = base_cat

    if failure_category in ("COMPILE_FAIL", "VERIFY_FAIL"):
        step4 = f"""
# Step 4: Target reproduces {failure_category} (non-timeout, non-zero exit)
timeout -k 1 {compile_to} env {env_prefix}{target_compile} >/dev/null 2>"$TMP/target.err"
T_RC=$?
[ "$T_RC" -ne 0 ] && [ "$T_RC" -ne 124 ] && [ "$T_RC" -ne 137 ] || exit 1
{"grep -Eiq 'verify|verifier|invariant|brace mismatch|elf.*check' \"$TMP/target.err\" || exit 1" if failure_category == "VERIFY_FAIL" else ""}
exit 0
"""
    elif failure_category == "COMPILE_TIMEOUT":
        step4 = f"""
# Step 4: Target reproduces COMPILE_TIMEOUT
timeout -k 1 {compile_to} env {env_prefix}{target_compile} >/dev/null 2>&1
T_RC=$?
[ "$T_RC" -eq 124 ] || [ "$T_RC" -eq 137 ] || exit 1
exit 0
"""
    elif failure_category == "LINK_FAIL":
        step4 = f"""
# Step 4: Target compiles but fails at LINK_FAIL
timeout -k 1 {compile_to} env {env_prefix}{target_compile} >/dev/null 2>&1 || exit 1
[ -f "$TMP/target.o" ] || exit 1
! timeout -k 1 {compile_to} {linker} "$TMP/target.o" -o "$TMP/target.bin" -lm >/dev/null 2>&1 || exit 1
exit 0
"""
    elif failure_category == "RUN_CRASH":
        step4 = f"""
# Step 4: Target compiles and links, then reproduces RUN_CRASH
timeout -k 1 {compile_to} env {env_prefix}{target_compile} >/dev/null 2>&1 || exit 1
[ -f "$TMP/target.o" ] || exit 1
timeout -k 1 {compile_to} {linker} "$TMP/target.o" -o "$TMP/target.bin" -lm >/dev/null 2>&1 || exit 1
timeout -k 1 {run_to} "$TMP/target.bin" >/dev/null 2>&1
R_RC=$?
[ "$R_RC" -ne 0 ] && [ "$R_RC" -ne 124 ] && [ "$R_RC" -ne 137 ] || exit 1
exit 0
"""
    elif failure_category == "RUN_TIMEOUT":
        step4 = f"""
# Step 4: Target compiles and links, then reproduces RUN_TIMEOUT
timeout -k 1 {compile_to} env {env_prefix}{target_compile} >/dev/null 2>&1 || exit 1
[ -f "$TMP/target.o" ] || exit 1
timeout -k 1 {compile_to} {linker} "$TMP/target.o" -o "$TMP/target.bin" -lm >/dev/null 2>&1 || exit 1
timeout -k 1 {run_to} "$TMP/target.bin" >/dev/null 2>&1
R_RC=$?
[ "$R_RC" -eq 124 ] || [ "$R_RC" -eq 137 ] || exit 1
exit 0
"""
    else:  # CHECKSUM_MISMATCH (default)
        step4 = f"""
# Step 4: Target compiles, links, runs with exit 0, and produces stdout != Clang stdout
timeout -k 1 {compile_to} env {env_prefix}{target_compile} >/dev/null 2>&1 || exit 1
[ -f "$TMP/target.o" ] || exit 1
timeout -k 1 {compile_to} {linker} "$TMP/target.o" -o "$TMP/target.bin" -lm >/dev/null 2>&1 || exit 1
timeout -k 1 {run_to} "$TMP/target.bin" >"$TMP/target.out" 2>/dev/null || exit 1
! cmp -s "$TMP/clang.out" "$TMP/target.out" || exit 1
exit 0
"""

    script = f"""#!/usr/bin/env bash
set -u
SRC={q(target_filename)}
TMP="$(mktemp -d /tmp/gpucc_phase2_cvise_step_XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

# Step 1: Strict ISO C99 syntax & type validity
timeout -k 1 10 {syntax_cmd_str} "$SRC" >/dev/null 2>&1 || exit 1

# Step 2: Zero Undefined Behavior under Clang UBSan + ASan (< 1.5s, exit 0, non-empty stdout)
# -ftrivial-auto-var-init=pattern fills uninitialized stack locals/arrays with 0xAA,
# while Step 3 GCC uses =zero (0x00), catching any uninitialized stack read introduced by cvise!
timeout -k 1 {compile_to} clang {clang_std_q} -O1 -ftrivial-auto-var-init=pattern -fsanitize=undefined,address -fno-sanitize-recover=all -w -I{csmith_inc_q} "$SRC" -o "$TMP/clang.bin" >/dev/null 2>&1 || exit 1
ASAN_OPTIONS=detect_leaks=0:abort_on_error=1:exitcode=77 \\
UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=0:exitcode=78 \\
timeout -k 1 1.5 "$TMP/clang.bin" >"$TMP/clang.out" 2>"$TMP/clang.err" || exit 1
[ -s "$TMP/clang.out" ] || exit 1
if grep -Eq "runtime error:|AddressSanitizer|UndefinedBehaviorSanitizer" "$TMP/clang.err"; then
    exit 1
fi

# Step 3: GCC {gcc_std_q} -O2 -w (-ftrivial-auto-var-init=zero) produces EXACT same stdout as Clang -O1
timeout -k 1 {compile_to} gcc {gcc_std_q} -O2 -ftrivial-auto-var-init=zero -w -I{csmith_inc_q} "$SRC" -o "$TMP/gcc.bin" -lm >/dev/null 2>&1 || exit 1
timeout -k 1 1.5 "$TMP/gcc.bin" >"$TMP/gcc.out" 2>/dev/null || exit 1
cmp -s "$TMP/clang.out" "$TMP/gcc.out" || exit 1
{step3_5}{step4}
"""
    with open(script_path, "w", encoding="utf-8") as f:
        f.write(script)
    os.chmod(script_path, os.stat(script_path).st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


def reduce_file(
    bug_c_path: str,
    target_cfg: TargetCompilerConfig,
    reduce_out_dir: str,
    reduce_jobs: int = 8,
    reduce_timeout: float = 600.0,
    expected_category: Optional[str] = None,
) -> Dict:
    """Run cvise reduction on a single failing C file with strict C99 + UBSan + GCC agreement gating."""
    bug_c_path = os.path.abspath(bug_c_path)
    if not os.path.isfile(bug_c_path):
        raise FileNotFoundError(f"Bug file not found: {bug_c_path}")

    orig_size = os.path.getsize(bug_c_path)
    orig_lines = sum(1 for _ in open(bug_c_path, "rb"))

    work_dir = tempfile.mkdtemp(prefix="gpucc_phase2_cvise_")
    temp_sock: Optional[str] = None
    orig_sock = target_cfg.daemon_sock
    if target_cfg.compiler == "gpucc-client" and not target_cfg.daemon_sock:
        if target_cfg._spawned_socks:
            target_cfg.daemon_sock = target_cfg._spawned_socks[0]
        else:
            temp_sock = f"/tmp/gpucc_p2_cvise_sock_{os.getpid()}.sock"
            target_cfg.daemon_sock = temp_sock
    try:
        # Step A: Determine failure category against Clang UBSan golden if not already provided
        ref_bin = os.path.join(work_dir, "orig_ref.bin")
        ok, reason, ref_out, golden_csum = run_clang_golden(
            bug_c_path,
            ref_bin,
            target_cfg.csmith_inc,
            target_cfg.compile_timeout,
            target_cfg.run_timeout,
            std=target_cfg.std,
        )
        # Allow non-checksum stdout for standalone synthetic C files as long as stdout is non-empty and UB-free
        if not ok and reason == "ref_no_checksum" and ref_out.strip():
            ok = True
            golden_csum = None
        if not ok:
            return {
                "ok": False,
                "error": f"Original file failed Clang UBSan/ASan golden check: {reason}",
                "orig_file": bug_c_path,
            }

        # Pre-warm single daemon before parallel cvise workers so they never race on auto-start
        if temp_sock:
            warm_dir = os.path.join(work_dir, "warm")
            os.makedirs(warm_dir, exist_ok=True)
            warm_c = os.path.join(warm_dir, "warm.c")
            with open(warm_c, "w", encoding="utf-8") as wf:
                wf.write("int main(void){return 0;}\n")
            w_cmd, w_env = target_cfg.build_compile_cmd(warm_c, os.path.join(warm_dir, "warm.o"), worker_id=0)
            run_cmd(w_cmd, timeout=max(15.0, target_cfg.compile_timeout), env=w_env)

        failing_opt_flag: Optional[str] = None
        require_o0_pass = False

        if expected_category is not None:
            base_cat, parsed_opt = split_failure_category(expected_category)
            failing_opt_flag = parsed_opt
            if failing_opt_flag is None and len(target_cfg.opt_levels) == 1:
                failing_opt_flag = target_cfg.opt_levels[0]
            if failing_opt_flag is None and len(target_cfg.opt_levels) > 1:
                eval_dir = os.path.join(work_dir, "eval_opt_detect")
                os.makedirs(eval_dir, exist_ok=True)
                mat_eval = evaluate_target_matrix(
                    bug_c_path, eval_dir, target_cfg, ref_out, golden_csum, worker_id=0
                )
                if mat_eval["status"] != "PASS":
                    failing_opt_flag = mat_eval.get("failing_opt_level")
                    require_o0_pass = bool(mat_eval.get("o0_passed", False))
            elif failing_opt_flag and failing_opt_flag != "-O0":
                o0_dir = os.path.join(work_dir, "probe_o0")
                os.makedirs(o0_dir, exist_ok=True)
                o0_res = evaluate_target(
                    bug_c_path, o0_dir, target_cfg, ref_out, golden_csum, worker_id=0, opt_flag="-O0"
                )
                require_o0_pass = o0_res["status"] == "PASS"
        else:
            eval_dir = os.path.join(work_dir, "eval_orig")
            os.makedirs(eval_dir, exist_ok=True)
            orig_eval = evaluate_target_matrix(
                bug_c_path, eval_dir, target_cfg, ref_out, golden_csum, worker_id=0
            )
            if orig_eval["status"] == "PASS":
                return {
                    "ok": False,
                    "error": "Target compiler PASSED on original file; nothing to reduce.",
                    "orig_file": bug_c_path,
                }
            expected_category = orig_eval["status"]
            failing_opt_flag = orig_eval.get("failing_opt_level")
            require_o0_pass = bool(orig_eval.get("o0_passed", False))

        # Step B: Determine strict syntax flags
        syntax_flags = compute_strict_syntax_flags(bug_c_path, target_cfg.csmith_inc, std=target_cfg.std)

        # Step C: Prepare cvise workspace
        cvise_dir = os.path.join(work_dir, "cvise_run")
        os.makedirs(cvise_dir, exist_ok=True)
        local_name = os.path.basename(bug_c_path)
        local_c = os.path.join(cvise_dir, local_name)
        shutil.copy2(bug_c_path, local_c)

        interesting_sh = os.path.join(cvise_dir, "interesting.sh")
        generate_interesting_script(
            interesting_sh,
            local_name,
            expected_category,
            syntax_flags,
            target_cfg,
            failing_opt_flag=failing_opt_flag,
            require_o0_pass=require_o0_pass,
        )

        # Verify original file passes interesting.sh BEFORE invoking cvise
        rc, out, err, timed_out, _ = run_cmd([interesting_sh], timeout=30, cwd=cvise_dir)
        if timed_out or rc != 0:
            return {
                "ok": False,
                "error": f"Initial file failed interesting.sh sanity check (rc={rc}, timed_out={timed_out}): {err[:400]}",
                "orig_file": bug_c_path,
                "category": expected_category,
            }

        # Step D: Run cvise
        cvise_bin = shutil.which("cvise")
        if not cvise_bin:
            raise RuntimeError("cvise binary not found in PATH")

        t0 = time.perf_counter()
        cvise_cmd = [cvise_bin, "-n", str(max(1, reduce_jobs)), interesting_sh, local_name]
        rc, c_out, c_err, timed_out, dt = run_cmd(cvise_cmd, timeout=reduce_timeout, cwd=cvise_dir)

        # Re-verify reduced output still passes interesting.sh
        v_rc, _, _, v_to, _ = run_cmd([interesting_sh], timeout=30, cwd=cvise_dir)
        if v_to or v_rc != 0:
            return {
                "ok": False,
                "error": f"Reduced file failed post-cvise verification (rc={v_rc})",
                "orig_file": bug_c_path,
                "category": expected_category,
            }

        os.makedirs(reduce_out_dir, exist_ok=True)
        stem = Path(bug_c_path).stem
        reduced_path = os.path.join(reduce_out_dir, f"{stem}_reduced.c")
        shutil.copy2(local_c, reduced_path)

        red_size = os.path.getsize(reduced_path)
        red_lines = sum(1 for _ in open(reduced_path, "rb"))
        return {
            "ok": True,
            "orig_file": bug_c_path,
            "reduced_file": reduced_path,
            "category": expected_category,
            "failing_opt_level": failing_opt_flag,
            "require_o0_pass": require_o0_pass,
            "orig_bytes": orig_size,
            "reduced_bytes": red_size,
            "orig_lines": orig_lines,
            "reduced_lines": red_lines,
            "reduction_pct": round(100.0 * (1.0 - (red_size / max(1, orig_size))), 2),
            "elapsed_s": round(time.perf_counter() - t0, 2),
            "cvise_rc": rc,
            "cvise_timed_out": timed_out,
        }
    finally:
        if temp_sock:
            try:
                run_cmd([target_cfg.compiler_bin, "--daemon-stop", "--daemon-sock", temp_sock], timeout=5)
            except Exception:
                pass
            for sp in (temp_sock, f"{temp_sock}.lock"):
                if os.path.exists(sp):
                    try:
                        os.unlink(sp)
                    except OSError:
                        pass
        target_cfg.daemon_sock = orig_sock
        shutil.rmtree(work_dir, ignore_errors=True)


def build_arg_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description="Csmith + Clang UBSan/ASan + cvise differential fuzzing pipeline for gpucc."
    )
    p.add_argument(
        "--compiler",
        choices=["gcc", "clang", "gpucc", "gpucc-client"],
        default="gcc",
        help="Target compiler to test (default: gcc)",
    )
    p.add_argument("--compiler-bin", default=None, help="Explicit path to target compiler binary")
    p.add_argument("--daemon-sock", default=None, help="Unix socket path for gpucc-client")
    p.add_argument(
        "--daemons",
        type=int,
        default=1,
        help="Shared gpucc daemon count when --daemon-sock is omitted (default: 1, capped at 2)",
    )
    p.add_argument("--verify", action="store_true", help="Pass --verify to gpucc/gpucc-client")
    p.add_argument("--no-verify", action="store_true", help="Disable automatic --verify under --opt-levels")
    p.add_argument(
        "--opt-levels",
        default="",
        help="Comma-separated optimization matrix (e.g. O0,O1,O2,O3,Os); empty = legacy single-mode compile",
    )
    p.add_argument("--csmith-inc", default=None, help="Override Csmith runtime header directory")
    p.add_argument("--seeds", type=int, default=100, help="Number of seeds to fuzz (default: 100)")
    p.add_argument("--seed-start", type=int, default=1, help="Starting seed integer (default: 1)")
    p.add_argument("--jobs", type=int, default=16, help="Parallel worker count (default: 16)")
    p.add_argument(
        "--std",
        choices=["c99", "c11", "c17", "c23", "gnu99", "gnu11", "gnu17", "gnu23"],
        default="c99",
        help="C language standard for target and Clang UBSan/ASan golden reference (default: c99)",
    )
    p.add_argument(
        "--profile",
        choices=["c99-core", "c99-full"],
        default="c99-core",
        help="Csmith generation profile: c99-core (--no-packed-struct) or c99-full (default: c99-core)",
    )
    p.add_argument(
        "--no-packed-struct",
        action="store_true",
        help="Explicitly disable #pragma pack even with --profile c99-full",
    )
    p.add_argument(
        "--csmith-args",
        default="",
        help="Additional custom arguments forwarded to csmith (quoted string)",
    )
    p.add_argument(
        "--compile-timeout", type=float, default=10.0, help="Compile timeout in seconds (default: 10)"
    )
    p.add_argument(
        "--run-timeout", type=float, default=2.0, help="Execution timeout in seconds (default: 2)"
    )
    p.add_argument(
        "--out-dir",
        default="/tmp/gpucc_phase2_csmith",
        help="Directory to save failing seeds and metadata JSON",
    )
    p.add_argument(
        "--auto-reduce",
        action="store_true",
        help="Automatically run cvise on failing seeds",
    )
    p.add_argument(
        "--reduce-file",
        default=None,
        help="Standalone mode: reduce a single failing .c file via cvise and exit",
    )
    p.add_argument(
        "--reduce-category",
        default=None,
        help="Optional explicit failure category (e.g. CHECKSUM_MISMATCH, WRONG_CHECKSUM@-O2, VERIFY_FAIL@-O3) to preserve during --reduce-file",
    )
    p.add_argument(
        "--reduce-out-dir",
        default=None,
        help="Directory to write reduced reproducers (default: --out-dir)",
    )
    p.add_argument(
        "--reduce-jobs",
        type=int,
        default=min(16, os.cpu_count() or 4),
        help="Parallelism (-n) passed to cvise (default: min(16, cpus))",
    )
    p.add_argument(
        "--reduce-timeout",
        type=float,
        default=600.0,
        help="Timeout in seconds per cvise reduction (default: 600)",
    )
    p.add_argument("--json-out", default=None, help="Write full JSON summary report to this path")
    return p


def _coalesce_hyphen_args(raw_argv: List[str]) -> List[str]:
    out: List[str] = []
    i = 0
    n = len(raw_argv)
    while i < n:
        tok = raw_argv[i]
        if tok in ("--opt-levels", "--std") and i + 1 < n and (
            raw_argv[i + 1].startswith("-O") or raw_argv[i + 1].startswith("-std=")
        ):
            out.append(f"{tok}={raw_argv[i + 1]}")
            i += 2
            continue
        out.append(tok)
        i += 1
    return out


def main() -> int:
    args = build_arg_parser().parse_args(_coalesce_hyphen_args(sys.argv[1:]))
    try:
        opt_levels = parse_opt_levels_csv(args.opt_levels)
        if args.reduce_category:
            split_failure_category(args.reduce_category)
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    eff_verify = bool(args.verify or (opt_levels and args.compiler in ("gpucc", "gpucc-client") and not args.no_verify))
    csmith_inc = detect_csmith_include(args.csmith_inc)
    target_cfg = TargetCompilerConfig(
        compiler=args.compiler,
        compiler_bin=args.compiler_bin,
        daemon_sock=args.daemon_sock,
        verify=eff_verify,
        compile_timeout=args.compile_timeout,
        run_timeout=args.run_timeout,
        csmith_inc=csmith_inc,
        daemons=args.daemons,
        std=args.std,
        opt_levels=opt_levels,
    )

    reduce_out_dir = args.reduce_out_dir or args.out_dir

    try:
        # Standalone reduction mode
        if args.reduce_file:
            print(
                f"[fuzz_csmith] Reducing {args.reduce_file} for compiler={args.compiler} "
                f"({target_cfg.compiler_bin}) using cvise -n {args.reduce_jobs}...",
                flush=True,
            )
            red = reduce_file(
                args.reduce_file,
                target_cfg,
                reduce_out_dir=reduce_out_dir,
                reduce_jobs=args.reduce_jobs,
                reduce_timeout=args.reduce_timeout,
                expected_category=args.reduce_category,
            )
            print(json.dumps(red, indent=2), flush=True)
            if args.json_out:
                os.makedirs(os.path.dirname(os.path.abspath(args.json_out)), exist_ok=True)
                with open(args.json_out, "w", encoding="utf-8") as jf:
                    json.dump(red, jf, indent=2)
            return 0 if red.get("ok") else 1

        # Build csmith flags
        csmith_flags: List[str] = []
        if args.profile == "c99-core" or args.no_packed_struct:
            csmith_flags.append("--no-packed-struct")
        if args.csmith_args:
            csmith_flags.extend(shlex.split(args.csmith_args))

        seeds = list(range(args.seed_start, args.seed_start + args.seeds))
        tmp_root = tempfile.mkdtemp(prefix=f"gpucc_phase2_csmith_{os.getpid()}_")

        opt_info = f" opt_levels={','.join(opt_levels)} verify={eff_verify}" if opt_levels else ""
        print(
            f"[fuzz_csmith] compiler={args.compiler} ({target_cfg.compiler_bin}) "
            f"std={args.std} ({target_cfg.std_flag}){opt_info} profile={args.profile} "
            f"seeds={args.seed_start}..{args.seed_start + args.seeds - 1} "
            f"({args.seeds} total) jobs={args.jobs} csmith_inc={csmith_inc}",
            flush=True,
        )

        t0 = time.perf_counter()
        results: List[Dict] = []
        counts: Counter = Counter()

        try:
            target_cfg.prewarm_daemons(tmp_root)
            max_w = max(1, args.jobs)
            slot_q: "queue.Queue[int]" = queue.Queue()
            for wid in range(max_w):
                slot_q.put(wid)

            def run_with_slot(seed: int) -> Dict:
                wid = slot_q.get()
                try:
                    return run_seed(seed, csmith_flags, target_cfg, tmp_root, args.out_dir, wid)
                finally:
                    slot_q.put(wid)

            with concurrent.futures.ThreadPoolExecutor(max_workers=max_w) as ex:
                fut_map = {ex.submit(run_with_slot, seed): seed for seed in seeds}

                done_n = 0
                for fut in concurrent.futures.as_completed(fut_map):
                    res = fut.result()
                    results.append(res)
                    counts[res["status"]] += 1
                    done_n += 1
                    if res["status"] not in ("PASS", "DISCARDED_REF"):
                        print(
                            f"  [FAIL] seed={res['seed']} status={res['status']} "
                            f"detail={str(res.get('detail', ''))[:120]}",
                            flush=True,
                        )
                    elif done_n % max(1, min(25, args.seeds // 4 or 1)) == 0 or done_n == args.seeds:
                        valid_so_far = done_n - counts["DISCARDED_REF"]
                        print(
                            f"  progress {done_n}/{args.seeds}: PASS={counts['PASS']}/{valid_so_far} "
                            f"(DISCARDED_REF={counts['DISCARDED_REF']}, "
                            f"FAIL={valid_so_far - counts['PASS']})",
                            flush=True,
                        )
        finally:
            shutil.rmtree(tmp_root, ignore_errors=True)

        wall_s = round(time.perf_counter() - t0, 3)
        results.sort(key=lambda r: r["seed"])

        failures = [r for r in results if r["status"] not in ("PASS", "DISCARDED_REF")]
        reductions: List[Dict] = []
        if args.auto_reduce and failures:
            print(f"[fuzz_csmith] Auto-reducing {len(failures)} failing seed(s)...", flush=True)
            for fail in failures:
                if "saved_c" in fail and os.path.isfile(fail["saved_c"]):
                    red = reduce_file(
                        fail["saved_c"],
                        target_cfg,
                        reduce_out_dir=reduce_out_dir,
                        reduce_jobs=args.reduce_jobs,
                        reduce_timeout=args.reduce_timeout,
                        expected_category=fail["status"],
                    )
                    reductions.append(red)

        valid_total = args.seeds - counts["DISCARDED_REF"]
        pass_rate = round(100.0 * counts["PASS"] / valid_total, 2) if valid_total > 0 else 0.0

        per_opt_counts: Dict[str, Dict[str, int]] = {}
        if opt_levels:
            for fl in opt_levels:
                c_fl: Counter = Counter()
                for r in results:
                    if r["status"] == "DISCARDED_REF":
                        continue
                    st_fl = r.get("per_opt_status", {}).get(fl, "UNKNOWN")
                    c_fl[st_fl] += 1
                per_opt_counts[fl] = dict(c_fl)

        summary = {
            "compiler": args.compiler,
            "compiler_bin": target_cfg.compiler_bin,
            "std": args.std,
            "std_flag": target_cfg.std_flag,
            "opt_levels": opt_levels,
            "verify": eff_verify,
            "profile": args.profile,
            "csmith_flags": csmith_flags,
            "csmith_inc": csmith_inc,
            "seed_start": args.seed_start,
            "seeds_requested": args.seeds,
            "valid_seeds": valid_total,
            "discarded_ref": counts["DISCARDED_REF"],
            "pass": counts["PASS"],
            "fail": len(failures),
            "pass_rate_pct": pass_rate,
            "counts": dict(counts),
            "per_opt_counts": per_opt_counts,
            "wall_s": wall_s,
            "failures": failures,
            "reductions": reductions,
        }

        print(
            f"\n[fuzz_csmith] SUMMARY: PASS={counts['PASS']}/{valid_total} ({pass_rate}%) | "
            f"DISCARDED_REF={counts['DISCARDED_REF']} | FAIL={len(failures)} | wall={wall_s}s",
            flush=True,
        )
        if per_opt_counts:
            print(f"  Per-Opt Matrix: {per_opt_counts}", flush=True)
        if counts:
            print(f"  Breakdown: {dict(counts)}", flush=True)

        if args.json_out:
            os.makedirs(os.path.dirname(os.path.abspath(args.json_out)), exist_ok=True)
            with open(args.json_out, "w", encoding="utf-8") as jf:
                json.dump(summary, jf, indent=2)

        return 0 if len(failures) == 0 and valid_total > 0 else 1
    finally:
        target_cfg.cleanup_daemons()


if __name__ == "__main__":
    sys.exit(main())
