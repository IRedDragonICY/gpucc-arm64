#!/usr/bin/env python3
"""
Master Multi-Optimization Differential Equivalence, Mixed-TU Link, Multi-TU Batch Wave,
and White-Box IR/x86-64 Transformation Test Runner & Quantitative Scorer for gpucc.

Validates tests/opt/ (and optional existing conformance suites via --also-suites) across:
  1. Full optimization matrix (-O0, -O1, -O2, -O3, -Os, -Ofast, -Og) vs Golden (gcc / clang / clang-ubsan)
  2. Mixed-TU cross-optimization linking (--mixed-opt: main@-O0 + extras@-O3 and main@-O3 + extras@-O0)
  3. Multi-TU GPU batch wave equivalence (--batch-check: --outdir wave at -O2/-O3 vs -O0/golden)
  4. White-box IR & x86-64 disassembly transformation directives and quantitative metrics (--check-transforms)

Pure Python 3.12 stdlib, zero external dependencies.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import queue
import re
import shlex
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import threading
import time
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Set, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OPT_TESTS_DIR = REPO_ROOT / "tests" / "opt"
TESTS_DIR = REPO_ROOT / "tests"
CONF_DIR = TESTS_DIR / "conformance"
C11_C23_DIR = TESTS_DIR / "c11_c23"
PP_DIR = TESTS_DIR / "preprocessor"

FLAGS_RE = re.compile(r"^\s*//\s*FLAGS:\s*(.+?)\s*$")
EXTRA_SOURCES_RE = re.compile(r"^\s*//\s*EXTRA_SOURCES:\s*(.+?)\s*$")
COMPILE_ONLY_RE = re.compile(r"^\s*//\s*(?:COMPILE_ONLY|MODE\s*:\s*compile[-_]only)\b", re.IGNORECASE)

OPT_PASS_RE = re.compile(r"^\s*//\s*OPT-PASS\s*:\s*(.+?)\s*$")
OPT_FUNC_RE = re.compile(r"^\s*//\s*OPT-FUNC\s*:\s*(.+?)\s*$")
OPT_DIRECTIVE_RE = re.compile(
    r"^\s*//\s*OPT-(BASELINE|TARGET)-(O0|O1|O2|O3|Os|Ofast|Og)-(IR-NOT|IR|ASM-NOT|ASM|METRIC)\s*:\s*(.+?)\s*$"
)

OPT_FLAG_STRIP_RE = re.compile(r"^-O(?:[0123sgz]|fast)?$")

CRASH_MARKERS = (
    "[CUDA ERROR]",
    "[GPUCC_DAEMON_FATAL]",
    "AddressSanitizer",
    "UndefinedBehaviorSanitizer",
    "Segmentation fault",
    "terminate called",
    "illegal memory access",
    "cudaErrorIllegalAddress",
    "cudaErrorAssert",
    "cudaErrorLaunchFailure",
    "INTERNAL COMPILER ERROR",
    "internal compiler error",
)

# IR opcodes classified for quantitative metrics
IR_MEM_OPCODES: Set[str] = {
    "IR_MOV_RM64",
    "IR_MOV_RM32",
    "IR_MOVSXD_RM",
    "IR_MOVSX_RM8",
    "IR_MOVZX_RM8",
    "IR_MOVSX_RM16",
    "IR_MOVZX_RM16",
    "IR_MOV_MR64",
    "IR_MOV_MR32",
    "IR_MOV_MR16",
    "IR_MOV_MR8",
    "IR_MOV_RIP_GOT",
    "IR_MOVSD_XM",
    "IR_MOVSD_MX",
    "IR_MOVSS_XM",
    "IR_MOVSS_MX",
    "IR_REP_MOVSB",
    "IR_REP_STOSB",
    "IR_XCHG_MR",
    "IR_LOCK_XADD_MR",
    "IR_LOCK_CMPXCHG_MR",
}
IR_CALL_OPCODES: Set[str] = {"IR_CALL_SYM", "IR_CALL_R64"}
IR_IDIV_OPCODES: Set[str] = {"IR_IDIV64", "IR_DIV64", "IR_IDIV32", "IR_DIV32"}
IR_IMUL_OPCODES: Set[str] = {
    "IR_IMUL_RR64",
    "IR_IMUL_RR32",
    "IR_IMUL_RRI64",
    "IR_IMUL_RRI32",
    "IR_MUL64",
    "IR_IMUL64",
}
IR_BRANCH_OPCODES: Set[str] = {"IR_JMP", "IR_JCC"}

X86_IDIV_MNEMS: Set[str] = {
    "idiv", "idivb", "idivw", "idivl", "idivq",
    "div", "divb", "divw", "divl", "divq",
}
X86_IMUL_MNEMS: Set[str] = {
    "imul", "imulb", "imulw", "imull", "imulq",
    "mul", "mulb", "mulw", "mull", "mulq",
}
X86_PUSH_MNEMS: Set[str] = {"push", "pushw", "pushl", "pushq", "pushf", "pushfq"}
X86_POP_MNEMS: Set[str] = {"pop", "popw", "popl", "popq", "popf", "popfq"}
X86_STRING_MEM_MNEMS: Set[str] = {
    "movsb", "movsw", "movsl", "movsd", "movsq",
    "stosb", "stosw", "stosl", "stosd", "stosq",
    "cmpsb", "cmpsw", "cmpsl", "cmpsd", "cmpsq",
    "scasb", "scasw", "scasl", "scasd", "scasq",
}


# ---------------------------------------------------------------------------
# Subprocess Execution with Anti-Deadlock Process-Group SIGKILL
# ---------------------------------------------------------------------------

@dataclass
class ProcResult:
    returncode: int
    stdout: bytes
    stderr: bytes
    timed_out: bool
    elapsed_s: float


def run_proc(
    cmd: Sequence[str],
    timeout: float,
    cwd: Optional[str] = None,
    env: Optional[Dict[str, str]] = None,
) -> ProcResult:
    """Execute subprocess in its own session/process-group and SIGKILL the group on timeout."""
    t0 = time.monotonic()
    try:
        proc = subprocess.Popen(
            list(cmd),
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            cwd=cwd,
            env=env,
            start_new_session=True,
        )
    except FileNotFoundError as exc:
        return ProcResult(127, b"", str(exc).encode("utf-8"), False, time.monotonic() - t0)

    try:
        out, err = proc.communicate(timeout=timeout)
        return ProcResult(proc.returncode, out, err, False, time.monotonic() - t0)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        except PermissionError:
            try:
                proc.kill()
            except ProcessLookupError:
                pass
        try:
            out, err = proc.communicate(timeout=2.0)
        except subprocess.TimeoutExpired:
            out, err = b"", b"timeout (killpg drain expired)"
        return ProcResult(-9, out, err, True, time.monotonic() - t0)


def first_err_line(raw: bytes, limit: int = 180) -> str:
    txt = raw.decode("utf-8", "replace").strip()
    if not txt:
        return ""
    for line in txt.splitlines():
        s = line.strip()
        if s:
            return s.replace("\t", " ")[:limit]
    return ""


def format_signal_name(returncode: int) -> str:
    sig = -returncode
    try:
        return signal.Signals(sig).name
    except ValueError:
        return f"SIG{sig}"


def default_compiler_bin(compiler: str) -> str:
    if compiler in ("gcc", "clang"):
        return shutil.which(compiler) or compiler
    if compiler in ("gpucc", "gpucc-client"):
        local = REPO_ROOT / "build" / compiler
        if local.exists():
            return str(local)
        fallback = Path("/root/gpucc/build") / compiler
        if fallback.exists():
            return str(fallback)
        return str(local)
    raise ValueError(f"Unsupported compiler: {compiler}")


def is_gpucc(compiler: str) -> bool:
    return compiler in ("gpucc", "gpucc-client")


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
        raise ValueError(f"Invalid optimization level '{raw}' (expected e.g. O0, O1, O2, O3, Os, Ofast, Og)")
    if lvl not in ("0", "1", "2", "3", "s", "g", "z", "fast"):
        raise ValueError(f"Unsupported optimization level '{raw}'")
    return f"-O{lvl}"


def opt_label(opt_flag: str) -> str:
    return opt_flag[1:] if opt_flag.startswith("-") else opt_flag


def parse_opt_levels_csv(csv_str: str) -> List[str]:
    out: List[str] = []
    for part in csv_str.split(","):
        p = part.strip()
        if not p:
            continue
        fl = normalize_opt_flag(p)
        if fl not in out:
            out.append(fl)
    if not out:
        raise ValueError("At least one optimization level must be specified in --opt-levels")
    return out


def normalize_std_flag(std_opt: Optional[str]) -> Optional[str]:
    if not std_opt:
        return None
    s = std_opt.strip()
    if not s:
        return None
    return s if s.startswith("-std=") else f"-std={s}"


_GCC_LT14_CACHE: Dict[str, bool] = {}
_GCC_CACHE_LOCK = threading.Lock()


def is_gcc_lt_14(gcc_bin: str) -> bool:
    with _GCC_CACHE_LOCK:
        if gcc_bin in _GCC_LT14_CACHE:
            return _GCC_LT14_CACHE[gcc_bin]
    lt14 = False
    res = run_proc([gcc_bin, "-dumpfullversion"], timeout=5.0)
    if res.returncode == 0:
        ver_txt = res.stdout.decode("utf-8", "replace").strip()
        m = re.match(r"^(\d+)", ver_txt)
        if m:
            lt14 = int(m.group(1)) < 14
    else:
        probe = run_proc([gcc_bin, "-std=c23", "-x", "c", "-E", "/dev/null"], timeout=5.0)
        lt14 = probe.returncode != 0
    with _GCC_CACHE_LOCK:
        _GCC_LT14_CACHE[gcc_bin] = lt14
    return lt14


def translate_flags_for_compiler(
    flags: Sequence[str], compiler: str, compiler_bin: str
) -> List[str]:
    map_c23 = compiler == "gcc" and is_gcc_lt_14(compiler_bin)
    out: List[str] = []
    for f in flags:
        if map_c23 and f == "-std=c23":
            out.append("-std=c2x")
        elif map_c23 and f == "-std=gnu23":
            out.append("-std=gnu2x")
        else:
            out.append(f)
    return out


def classify_compile_failure(
    returncode: int, stdout: bytes, stderr: bytes, verify: bool
) -> Tuple[str, str]:
    combined = (stderr + b"\n" + stdout).decode("utf-8", "replace")
    low = combined.lower()
    err_line = first_err_line(stderr or stdout)
    for marker in CRASH_MARKERS:
        if marker in combined:
            return "COMPILER_CRASH", f"crash marker '{marker}': {err_line}"
    if verify and (
        "verify" in low
        or "ir_verify" in low
        or "elf_verify" in low
        or "unmatched_braces" in low
        or "verification failed" in low
    ):
        for line in combined.splitlines():
            if any(k in line.lower() for k in ("verify", "unmatched", "invariant")):
                err_line = line.strip().replace("\t", " ")[:180]
                break
        return "VERIFY_FAIL", f"verify exit {returncode}: {err_line}"
    if any(
        tok in low
        for tok in (
            "undefined reference",
            "collect2:",
            "/usr/bin/ld:",
            "ld returned",
            "multiple definition",
            "relocation truncated",
            "bad reloc",
            "link failed",
        )
    ):
        return "LINK_FAIL", f"link exit {returncode}: {err_line}"
    if returncode < 0:
        return "COMPILER_CRASH", f"compiler killed by {format_signal_name(returncode)}: {err_line}"
    return "COMPILE_FAIL", f"compile exit {returncode}: {err_line}"


# ---------------------------------------------------------------------------
# Private Daemon Socket Pool (VRAM-safe, zero pkill)
# ---------------------------------------------------------------------------

class DaemonPool:
    """Manages private gpucc-client daemon sockets and shuts down owned sockets in finally:."""

    def __init__(
        self,
        compiler: str,
        compiler_bin: str,
        jobs: int,
        num_daemons: int = 1,
        explicit_sock: Optional[str] = None,
    ):
        self.compiler = compiler
        self.compiler_bin = compiler_bin
        self.enabled = compiler == "gpucc-client"
        self.sockets: List[str] = []
        self.owned_sockets: Set[str] = set()
        self.pool: "queue.Queue[Optional[str]]" = queue.Queue()
        self._used_sockets: Set[str] = set()
        self._lock = threading.Lock()
        pid = os.getpid()

        if self.enabled:
            if explicit_sock:
                existed = os.path.exists(explicit_sock)
                self.sockets.append(explicit_sock)
                if not existed:
                    self.owned_sockets.add(explicit_sock)
                for _ in range(max(1, jobs)):
                    self.pool.put(explicit_sock)
            else:
                nd = max(1, min(num_daemons, jobs))
                for wid in range(nd):
                    sock = f"/tmp/gpucc_6a3_opt_{pid}_{wid}.sock"
                    self.sockets.append(sock)
                    self.owned_sockets.add(sock)
                    self.pool.put(sock)
        elif compiler == "gpucc":
            nd = max(1, min(num_daemons, jobs))
            for _ in range(nd):
                self.pool.put(None)
        else:
            for _ in range(max(1, jobs)):
                self.pool.put(None)

    def prewarm(self, timeout_s: float = 30.0) -> None:
        if not self.enabled:
            return
        unique_socks = list(dict.fromkeys(self.sockets))
        with tempfile.TemporaryDirectory(prefix="gpucc_opt_warm_") as td:
            warm_c = os.path.join(td, "warm.c")
            warm_o = os.path.join(td, "warm.o")
            with open(warm_c, "w", encoding="utf-8") as wf:
                wf.write("int _gpucc_opt_warm(void) { return 0; }\n")
            for sock in unique_socks:
                with self._lock:
                    self._used_sockets.add(sock)
                tms = max(15000, int(timeout_s * 1000))
                env = os.environ.copy()
                env["GPUCC_TIMEOUT_MS"] = str(tms)
                env["GPUCC_DAEMON_SOCK"] = sock
                run_proc(
                    [self.compiler_bin, "--daemon-sock", sock, "--timeout-ms", str(tms), "-c", warm_c, "-o", warm_o],
                    timeout=max(30.0, timeout_s + 5.0),
                    env=env,
                )

    def acquire(self) -> Optional[str]:
        sock = self.pool.get()
        if sock:
            with self._lock:
                self._used_sockets.add(sock)
        return sock

    def release(self, sock: Optional[str]) -> None:
        self.pool.put(sock)

    def reset_socket(self, sock: Optional[str]) -> None:
        if not self.enabled or not sock or sock not in self.owned_sockets:
            return
        run_proc([self.compiler_bin, "--daemon-stop", "--daemon-sock", sock], timeout=4.0)

    def shutdown_all(self) -> None:
        if not self.enabled:
            return
        with self._lock:
            to_stop = [s for s in self._used_sockets if s in self.owned_sockets]
            for s in self.owned_sockets:
                if s not in to_stop and os.path.exists(s):
                    to_stop.append(s)
        for sock in to_stop:
            run_proc([self.compiler_bin, "--daemon-stop", "--daemon-sock", sock], timeout=5.0)
            for p in (sock, f"{sock}.lock"):
                try:
                    if os.path.exists(p):
                        os.unlink(p)
                except OSError:
                    pass


# ---------------------------------------------------------------------------
# Test Case Discovery & Metadata Parsing
# ---------------------------------------------------------------------------

@dataclass
class OptTestCase:
    suite: str
    category: str
    rel_path: str
    src_path: Path
    include_dirs: List[Path] = field(default_factory=list)
    extra_sources: List[Path] = field(default_factory=list)
    per_file_flags: List[str] = field(default_factory=list)
    extra_flags_gcc: List[str] = field(default_factory=list)
    extra_flags_gpucc: List[str] = field(default_factory=list)
    expected_stdout_path: Optional[Path] = None
    has_explicit_std: bool = False
    compile_only: bool = False
    has_transform_directives: bool = False

    @property
    def test_id(self) -> str:
        return f"{self.suite}/{self.rel_path}"


def parse_c_file_metadata(
    src_path: Path, default_std: Optional[str] = None
) -> Tuple[List[str], List[Path], bool, bool, bool]:
    """
    Parse top-of-file // FLAGS:, // EXTRA_SOURCES:, // COMPILE_ONLY,
    and detect presence of // OPT-* white-box transform directives anywhere in file.
    """
    flags: List[str] = []
    extra_sources: List[Path] = []
    has_flags = False
    compile_only = False
    has_transforms = False

    with open(src_path, "r", encoding="utf-8", errors="replace") as f:
        for idx, line in enumerate(f):
            if idx < 40:
                m_flags = FLAGS_RE.match(line)
                if m_flags:
                    flags.extend(shlex.split(m_flags.group(1)))
                    has_flags = True
                    continue
                m_extra = EXTRA_SOURCES_RE.match(line)
                if m_extra:
                    for rel in shlex.split(m_extra.group(1)):
                        extra_sources.append((src_path.parent / rel).resolve())
                    continue
                if COMPILE_ONLY_RE.match(line):
                    compile_only = True
                    continue
            if not has_transforms and (OPT_DIRECTIVE_RE.match(line) or OPT_PASS_RE.match(line)):
                has_transforms = True

    has_explicit_std = any(f.startswith("-std=") for f in flags)
    if default_std is not None:
        if not has_flags:
            flags = [default_std]
        elif not has_explicit_std:
            flags = [default_std] + flags

    return flags, extra_sources, has_explicit_std, compile_only, has_transforms


def discover_opt_tests(
    tests_dir: Path,
    categories: Optional[Set[str]] = None,
) -> Tuple[List[OptTestCase], List[Path]]:
    """
    Recursively discover *.c under tests_dir using two-pass helper exclusion:
      1. Exclude helpers/ directories, *_helper.c, and *.inc files.
      2. Exclude any .c file referenced in another test's // EXTRA_SOURCES: directive.
    Also returns transform-annotated .c files for --check-transforms.
    """
    if not tests_dir.is_dir():
        return [], []

    candidates: List[Path] = []
    for src in sorted(tests_dir.rglob("*.c")):
        rel_parts = src.relative_to(tests_dir).parts
        if "helpers" in rel_parts or src.name.endswith("_helper.c") or src.name.endswith(".inc"):
            continue
        candidates.append(src)

    parsed_meta: Dict[Path, Tuple[List[str], List[Path], bool, bool, bool]] = {}
    referenced_helpers: Set[Path] = set()
    for src in candidates:
        meta = parse_c_file_metadata(src, default_std="-std=c17")
        parsed_meta[src] = meta
        for es in meta[1]:
            referenced_helpers.add(es.resolve())

    cases: List[OptTestCase] = []
    transform_files: List[Path] = []

    for src in candidates:
        if src.resolve() in referenced_helpers:
            continue
        flags, extra_sources, has_explicit_std, compile_only, has_transforms = parsed_meta[src]
        rel = src.relative_to(tests_dir)
        rel_parts = rel.parts
        cat = rel_parts[0] if len(rel_parts) > 1 else (tests_dir.name or "root")

        if cat == "transforms" or has_transforms or "transforms" in rel_parts:
            if has_transforms:
                transform_files.append(src)

        if categories is not None and cat not in categories:
            continue

        exp = Path(str(src) + ".expected")
        inc_dirs = [src.parent]
        if tests_dir not in inc_dirs:
            inc_dirs.append(tests_dir)

        cases.append(
            OptTestCase(
                suite="opt",
                category=cat,
                rel_path=rel.as_posix(),
                src_path=src,
                include_dirs=inc_dirs,
                extra_sources=extra_sources,
                per_file_flags=flags,
                expected_stdout_path=exp if exp.exists() else None,
                has_explicit_std=has_explicit_std,
                compile_only=compile_only,
                has_transform_directives=has_transforms,
            )
        )

    return cases, transform_files


def load_excluded_set(dir_path: Path) -> Set[str]:
    excl_file = dir_path / "excluded_non_standard.txt"
    excluded: Set[str] = set()
    if not excl_file.exists():
        return excluded
    with open(excl_file, "r", encoding="utf-8") as f:
        for line in f:
            s = line.split("#", 1)[0].strip()
            if s:
                excluded.add(s)
    return excluded


def discover_extra_suite(suite: str, torture_limit: int = 100) -> List[OptTestCase]:
    suite = suite.strip()
    cases: List[OptTestCase] = []

    if suite in ("c11-c23", "c11_c23"):
        if not C11_C23_DIR.is_dir():
            return []
        cands = [
            s
            for s in sorted(C11_C23_DIR.rglob("*.c"))
            if "helpers" not in s.relative_to(C11_C23_DIR).parts and not s.name.endswith("_helper.c")
        ]
        ref_helpers: Set[Path] = set()
        metas = {}
        for s in cands:
            m = parse_c_file_metadata(s, default_std="-std=c17")
            metas[s] = m
            for es in m[1]:
                ref_helpers.add(es.resolve())
        for s in cands:
            if s.resolve() in ref_helpers:
                continue
            flags, extra_sources, has_explicit_std, compile_only, _ = metas[s]
            rel = s.relative_to(C11_C23_DIR)
            cat = rel.parts[0] if len(rel.parts) > 1 else "c11-c23"
            cases.append(
                OptTestCase(
                    suite="c11-c23",
                    category=cat,
                    rel_path=rel.as_posix(),
                    src_path=s,
                    include_dirs=[s.parent, C11_C23_DIR],
                    extra_sources=extra_sources,
                    per_file_flags=flags,
                    has_explicit_std=has_explicit_std,
                    compile_only=compile_only,
                )
            )
        return cases

    if suite == "c-testsuite":
        ct_dir = CONF_DIR / "c-testsuite"
        if not ct_dir.is_dir():
            return []
        excluded = load_excluded_set(ct_dir)
        for s in sorted(ct_dir.glob("*.c")):
            if s.name in excluded:
                continue
            exp = Path(str(s) + ".expected")
            cases.append(
                OptTestCase(
                    suite="c-testsuite",
                    category="c-testsuite",
                    rel_path=s.name,
                    src_path=s,
                    include_dirs=[ct_dir],
                    expected_stdout_path=exp if exp.exists() else None,
                )
            )
        return cases

    if suite == "gcc-torture":
        gt_dir = CONF_DIR / "gcc-torture"
        if not gt_dir.is_dir():
            return []
        excluded = load_excluded_set(gt_dir)
        all_gt = [s for s in sorted(gt_dir.glob("*.c")) if s.name not in excluded]
        if torture_limit and torture_limit > 0:
            all_gt = all_gt[:torture_limit]
        for s in all_gt:
            cases.append(
                OptTestCase(
                    suite="gcc-torture",
                    category="gcc-torture",
                    rel_path=s.name,
                    src_path=s,
                    include_dirs=[gt_dir],
                )
            )
        return cases

    if suite == "existing":
        specs = [
            ("c99_torture.c", [], []),
            ("kernel_features_test.c", ["-O1", "-fno-inline", "-funsigned-char"], ["-D__GNUC__=13", "-funsigned-char"]),
            ("asm_torture.c", [], []),
        ]
        for fn, f_gcc, f_gpu in specs:
            sp = TESTS_DIR / fn
            if sp.exists():
                cases.append(
                    OptTestCase(
                        suite="existing",
                        category="existing",
                        rel_path=fn,
                        src_path=sp,
                        include_dirs=[TESTS_DIR],
                        extra_flags_gcc=f_gcc,
                        extra_flags_gpucc=f_gpu,
                    )
                )
        return cases

    if suite == "preprocessor":
        if not PP_DIR.is_dir():
            return []
        for s in sorted(PP_DIR.glob("*.c")):
            cases.append(
                OptTestCase(
                    suite="preprocessor",
                    category="preprocessor",
                    rel_path=s.name,
                    src_path=s,
                    include_dirs=[PP_DIR],
                )
            )
        return cases

    raise ValueError(f"Unsupported --also-suites entry: '{suite}'")


# ---------------------------------------------------------------------------
# Compiler Command Builders & Execution Helpers
# ---------------------------------------------------------------------------

def effective_flags_for_case(
    tc: OptTestCase,
    compiler: str,
    compiler_bin: str,
    cli_std_flag: Optional[str] = None,
    opt_flag: Optional[str] = None,
) -> List[str]:
    base = list(tc.extra_flags_gpucc if is_gpucc(compiler) else tc.extra_flags_gcc)
    pf = list(tc.per_file_flags)
    if cli_std_flag and not tc.has_explicit_std:
        pf = [cli_std_flag] + [f for f in pf if not f.startswith("-std=")]
    combined = base + pf
    if opt_flag is not None:
        combined = [f for f in combined if not OPT_FLAG_STRIP_RE.match(f)]
        combined.append(opt_flag)
    return translate_flags_for_compiler(combined, compiler, compiler_bin)


def build_compile_cmd(
    compiler: str,
    compiler_bin: str,
    sources: Sequence[Path],
    out_path: str,
    include_dirs: Sequence[Path],
    flags: Sequence[str],
    compile_only: bool = False,
    verify: bool = True,
    timeout_ms: int = 15000,
    daemon_sock: Optional[str] = None,
    dump_ir: bool = False,
    link_math: bool = True,
) -> List[str]:
    eff_flags = translate_flags_for_compiler(flags, compiler, compiler_bin)
    has_pthread = "-pthread" in eff_flags or "-lpthread" in eff_flags
    has_std = any(f.startswith("-std=") for f in eff_flags)

    cmd: List[str] = [compiler_bin]
    if is_gpucc(compiler):
        if compiler == "gpucc-client" and daemon_sock:
            cmd.extend(["--daemon-sock", daemon_sock])
        cmd.extend(["--timeout-ms", str(timeout_ms)])
        if verify:
            cmd.append("--verify")
        if dump_ir:
            cmd.append("--dump-ir")
        for inc in include_dirs:
            cmd.append(f"-I{inc}")
        cmd.extend(eff_flags)
        if compile_only:
            cmd.append("-c")
        for s in sources:
            cmd.append(str(s))
        if not compile_only:
            if has_pthread and "-pthread" not in cmd:
                cmd.append("-pthread")
            if link_math:
                cmd.append("-lm")
        cmd.extend(["-o", out_path])
    else:
        if not has_std:
            cmd.append("-std=gnu99")
        cmd.append("-w")
        if not any(f.startswith("-O") for f in eff_flags):
            cmd.append("-O0")
        for inc in include_dirs:
            cmd.append(f"-I{inc}")
        cmd.extend(eff_flags)
        if compile_only:
            cmd.append("-c")
        for s in sources:
            cmd.append(str(s))
        if not compile_only:
            if has_pthread and "-pthread" not in cmd:
                cmd.append("-pthread")
            if link_math:
                cmd.append("-lm")
        cmd.extend(["-o", out_path])
    return cmd


def build_compiler_env(
    compiler: str, timeout_ms: int, daemon_sock: Optional[str] = None
) -> Dict[str, str]:
    env = os.environ.copy()
    env["LC_ALL"] = "C"
    if is_gpucc(compiler):
        env["GPUCC_TIMEOUT_MS"] = str(timeout_ms)
        if daemon_sock:
            env["GPUCC_DAEMON_SOCK"] = daemon_sock
    return env


def run_with_daemon(
    daemon_pool: DaemonPool,
    compiler: str,
    timeout_s: float,
    timeout_ms: int,
    cmd_builder,
) -> ProcResult:
    sock = daemon_pool.acquire()
    try:
        env = build_compiler_env(compiler, timeout_ms, daemon_sock=sock)
        cmd = cmd_builder(sock)
        res = run_proc(cmd, timeout=timeout_s, env=env)
        if res.timed_out or (is_gpucc(compiler) and res.returncode == 124):
            daemon_pool.reset_socket(sock)
        return res
    finally:
        daemon_pool.release(sock)


# ---------------------------------------------------------------------------
# Golden Reference Evaluation (none | gcc | clang | clang-ubsan)
# ---------------------------------------------------------------------------

@dataclass
class GoldenOutcome:
    ok: bool
    compile_only: bool = False
    returncode: int = 0
    stdout: bytes = b""
    error: str = ""


def evaluate_golden(
    tc: OptTestCase,
    golden_mode: str,
    work_dir: str,
    timeout_s: float,
    cli_std_flag: Optional[str] = None,
) -> GoldenOutcome:
    if tc.compile_only:
        return GoldenOutcome(ok=True, compile_only=True)

    if golden_mode == "none":
        exp_out = tc.expected_stdout_path.read_bytes() if (tc.expected_stdout_path and tc.expected_stdout_path.exists()) else b""
        return GoldenOutcome(ok=True, compile_only=False, returncode=0, stdout=exp_out)

    g_comp = "clang" if golden_mode in ("clang", "clang-ubsan") else "gcc"
    g_bin = default_compiler_bin(g_comp)
    g_flags = effective_flags_for_case(tc, g_comp, g_bin, cli_std_flag=cli_std_flag)

    if golden_mode == "clang-ubsan":
        g_flags = [f for f in g_flags if not OPT_FLAG_STRIP_RE.match(f)]
        g_flags.extend(["-O1", "-fsanitize=undefined", "-fno-sanitize-recover=all"])

    all_sources = [tc.src_path] + list(tc.extra_sources)
    ref_exe = os.path.join(work_dir, "golden.out")
    ref_run = os.path.join(work_dir, "golden_run")
    os.makedirs(ref_run, exist_ok=True)

    cmd = build_compile_cmd(
        compiler=g_comp,
        compiler_bin=g_bin,
        sources=all_sources,
        out_path=ref_exe,
        include_dirs=tc.include_dirs,
        flags=g_flags,
        compile_only=False,
        verify=False,
    )
    cr = run_proc(cmd, timeout=timeout_s)
    if cr.timed_out:
        return GoldenOutcome(ok=False, error=f"golden ({golden_mode}) compile timeout")
    if cr.returncode != 0:
        err_txt = (cr.stderr + b"\n" + cr.stdout).decode("utf-8", "replace")
        # Transform-only TUs without main() fall back cleanly to compile-only verification
        if tc.has_transform_directives and "undefined reference to `main'" in err_txt or (
            tc.has_transform_directives and "undefined reference to 'main'" in err_txt
        ):
            obj_probe = os.path.join(work_dir, "golden_probe.o")
            c_only_cmd = build_compile_cmd(
                compiler=g_comp,
                compiler_bin=g_bin,
                sources=[tc.src_path],
                out_path=obj_probe,
                include_dirs=tc.include_dirs,
                flags=g_flags,
                compile_only=True,
                verify=False,
                link_math=False,
            )
            c_probe = run_proc(c_only_cmd, timeout=timeout_s)
            if not c_probe.timed_out and c_probe.returncode == 0:
                return GoldenOutcome(ok=True, compile_only=True)
        return GoldenOutcome(
            ok=False,
            error=f"golden ({golden_mode}) compile fail (rc={cr.returncode}): {first_err_line(cr.stderr or cr.stdout)}",
        )

    run_env = os.environ.copy()
    if golden_mode == "clang-ubsan":
        run_env["UBSAN_OPTIONS"] = "halt_on_error=1:print_stacktrace=0:exitcode=78"

    rr = run_proc([ref_exe], timeout=timeout_s, cwd=ref_run, env=run_env)
    if rr.timed_out:
        return GoldenOutcome(ok=False, error=f"golden ({golden_mode}) execution timeout")
    if golden_mode == "clang-ubsan":
        err_s = rr.stderr.decode("utf-8", "replace")
        if rr.returncode == 78 or "runtime error:" in err_s or "UndefinedBehaviorSanitizer" in err_s:
            return GoldenOutcome(
                ok=False,
                error=f"golden clang-ubsan detected UB: {first_err_line(rr.stderr)}",
            )
    if rr.returncode < 0:
        return GoldenOutcome(
            ok=False,
            error=f"golden ({golden_mode}) crashed with {format_signal_name(rr.returncode)}",
        )

    exp_stdout = rr.stdout
    if tc.expected_stdout_path and tc.expected_stdout_path.exists():
        exp_file_bytes = tc.expected_stdout_path.read_bytes()
        if rr.stdout != exp_file_bytes:
            return GoldenOutcome(
                ok=False,
                error=f"golden stdout ({len(rr.stdout)}B) != .expected ({len(exp_file_bytes)}B)",
            )
    return GoldenOutcome(ok=True, compile_only=False, returncode=rr.returncode, stdout=exp_stdout)


# ---------------------------------------------------------------------------
# Matrix + Mixed-Opt Execution per Test Case
# ---------------------------------------------------------------------------

@dataclass
class OptCaseResult:
    test_id: str
    suite: str
    category: str
    passed: bool
    status: str  # PASS, FAIL, TIMEOUT
    failure_category: str = ""
    reason: str = ""
    elapsed_s: float = 0.0
    per_opt: Dict[str, str] = field(default_factory=dict)
    mixed_opt: Dict[str, str] = field(default_factory=dict)
    expected_rc: int = 0
    expected_stdout: bytes = field(default=b"", repr=False)
    compile_only: bool = False


def execute_opt_matrix_case(
    tc: OptTestCase,
    compiler: str,
    compiler_bin: str,
    opt_levels: Sequence[str],
    golden_mode: str,
    mixed_opt: bool,
    verify: bool,
    timeout_s: float,
    daemon_pool: DaemonPool,
    cli_std_flag: Optional[str] = None,
) -> OptCaseResult:
    t0 = time.monotonic()
    timeout_ms = max(2000, int(max(1.0, timeout_s - 2.0) * 1000))
    all_sources = [tc.src_path] + list(tc.extra_sources)

    for sp in all_sources:
        if not sp.exists():
            return OptCaseResult(
                test_id=tc.test_id,
                suite=tc.suite,
                category=tc.category,
                passed=False,
                status="FAIL",
                failure_category="MISSING_SOURCE",
                reason=f"missing source: {sp}",
                elapsed_s=time.monotonic() - t0,
            )

    with tempfile.TemporaryDirectory(prefix="gpucc_opt_case_") as td:
        golden = evaluate_golden(tc, golden_mode, td, timeout_s, cli_std_flag=cli_std_flag)
        if not golden.ok:
            return OptCaseResult(
                test_id=tc.test_id,
                suite=tc.suite,
                category=tc.category,
                passed=False,
                status="FAIL",
                failure_category="GOLDEN_FAIL",
                reason=golden.error,
                elapsed_s=time.monotonic() - t0,
            )

        per_opt_status: Dict[str, str] = {}
        baseline_rc: Optional[int] = None
        baseline_stdout: Optional[bytes] = None
        first_fail_status = ""
        first_fail_cat = ""
        first_fail_reason = ""

        for opt_fl in opt_levels:
            lbl = opt_label(opt_fl)
            lvl_flags = effective_flags_for_case(
                tc, compiler, compiler_bin, cli_std_flag=cli_std_flag, opt_flag=opt_fl
            )
            if golden.compile_only:
                out_obj = os.path.join(td, f"dut_{lbl}.o")
                cr = run_with_daemon(
                    daemon_pool,
                    compiler,
                    timeout_s,
                    timeout_ms,
                    lambda sock, f=lvl_flags, o=out_obj: build_compile_cmd(
                        compiler=compiler,
                        compiler_bin=compiler_bin,
                        sources=[tc.src_path],
                        out_path=o,
                        include_dirs=tc.include_dirs,
                        flags=f,
                        compile_only=True,
                        verify=verify,
                        timeout_ms=timeout_ms,
                        daemon_sock=sock,
                        link_math=False,
                    ),
                )
                if cr.timed_out or (is_gpucc(compiler) and cr.returncode == 124):
                    per_opt_status[opt_fl] = "COMPILE_TIMEOUT"
                    if not first_fail_status:
                        first_fail_status = "TIMEOUT"
                        first_fail_cat = f"COMPILE_TIMEOUT@{opt_fl}"
                        first_fail_reason = f"{opt_fl} compile timeout"
                    continue
                if cr.returncode != 0 or not os.path.exists(out_obj):
                    cat, msg = classify_compile_failure(cr.returncode, cr.stdout, cr.stderr, verify)
                    per_opt_status[opt_fl] = cat
                    if not first_fail_status:
                        first_fail_status = "FAIL"
                        first_fail_cat = f"{cat}@{opt_fl}"
                        first_fail_reason = f"{opt_fl}: {msg}"
                    continue
                per_opt_status[opt_fl] = "PASS"
                continue

            out_exe = os.path.join(td, f"dut_{lbl}.out")
            run_dir = os.path.join(td, f"run_{lbl}")
            os.makedirs(run_dir, exist_ok=True)
            cr = run_with_daemon(
                daemon_pool,
                compiler,
                timeout_s,
                timeout_ms,
                lambda sock, f=lvl_flags, o=out_exe: build_compile_cmd(
                    compiler=compiler,
                    compiler_bin=compiler_bin,
                    sources=all_sources,
                    out_path=o,
                    include_dirs=tc.include_dirs,
                    flags=f,
                    compile_only=False,
                    verify=verify,
                    timeout_ms=timeout_ms,
                    daemon_sock=sock,
                ),
            )
            if cr.timed_out or (is_gpucc(compiler) and cr.returncode == 124):
                per_opt_status[opt_fl] = "COMPILE_TIMEOUT"
                if not first_fail_status:
                    first_fail_status = "TIMEOUT"
                    first_fail_cat = f"COMPILE_TIMEOUT@{opt_fl}"
                    first_fail_reason = f"{opt_fl} compile timeout"
                continue
            if cr.returncode != 0 or not os.path.exists(out_exe):
                cat, msg = classify_compile_failure(cr.returncode, cr.stdout, cr.stderr, verify)
                per_opt_status[opt_fl] = cat
                if not first_fail_status:
                    first_fail_status = "FAIL"
                    first_fail_cat = f"{cat}@{opt_fl}"
                    first_fail_reason = f"{opt_fl}: {msg}"
                continue

            rr = run_proc([out_exe], timeout=timeout_s, cwd=run_dir)
            if rr.timed_out:
                per_opt_status[opt_fl] = "RUN_TIMEOUT"
                if not first_fail_status:
                    first_fail_status = "TIMEOUT"
                    first_fail_cat = f"RUN_TIMEOUT@{opt_fl}"
                    first_fail_reason = f"{opt_fl} execution timeout"
                continue
            if rr.returncode < 0:
                per_opt_status[opt_fl] = "RUNTIME_CRASH"
                if not first_fail_status:
                    first_fail_status = "FAIL"
                    first_fail_cat = f"RUNTIME_CRASH@{opt_fl}"
                    first_fail_reason = f"{opt_fl} killed by {format_signal_name(rr.returncode)}"
                continue

            if golden_mode != "none":
                if rr.returncode != golden.returncode:
                    per_opt_status[opt_fl] = "EXIT_MISMATCH"
                    if not first_fail_status:
                        first_fail_status = "FAIL"
                        first_fail_cat = f"EXIT_MISMATCH@{opt_fl}"
                        first_fail_reason = f"{opt_fl} exit {rr.returncode} != golden {golden.returncode}"
                    continue
                if rr.stdout != golden.stdout:
                    per_opt_status[opt_fl] = "STDOUT_MISMATCH"
                    if not first_fail_status:
                        first_fail_status = "FAIL"
                        first_fail_cat = f"STDOUT_MISMATCH@{opt_fl}"
                        first_fail_reason = (
                            f"{opt_fl} stdout ({len(rr.stdout)}B) != golden ({len(golden.stdout)}B)"
                        )
                    continue
            else:
                if tc.expected_stdout_path and tc.expected_stdout_path.exists():
                    if rr.stdout != golden.stdout:
                        per_opt_status[opt_fl] = "STDOUT_MISMATCH"
                        if not first_fail_status:
                            first_fail_status = "FAIL"
                            first_fail_cat = f"STDOUT_MISMATCH@{opt_fl}"
                            first_fail_reason = f"{opt_fl} stdout != .expected"
                        continue
                if baseline_rc is None:
                    if rr.returncode != 0:
                        per_opt_status[opt_fl] = "RUNTIME_FAIL"
                        if not first_fail_status:
                            first_fail_status = "FAIL"
                            first_fail_cat = f"RUNTIME_FAIL@{opt_fl}"
                            first_fail_reason = f"{opt_fl} exited with {rr.returncode}"
                        continue
                    baseline_rc = rr.returncode
                    baseline_stdout = rr.stdout
                else:
                    if rr.returncode != baseline_rc or rr.stdout != baseline_stdout:
                        per_opt_status[opt_fl] = "OPT_EQUIV_MISMATCH"
                        if not first_fail_status:
                            first_fail_status = "FAIL"
                            first_fail_cat = f"OPT_EQUIV_MISMATCH@{opt_fl}"
                            first_fail_reason = f"{opt_fl} output differed from {opt_levels[0]}"
                        continue

            per_opt_status[opt_fl] = "PASS"
            if baseline_rc is None:
                baseline_rc = rr.returncode
                baseline_stdout = rr.stdout

        exp_rc = golden.returncode if golden_mode != "none" else (baseline_rc or 0)
        exp_out = golden.stdout if golden_mode != "none" else (baseline_stdout or b"")

        # Optional Mixed-TU Cross-Optimization Check (--mixed-opt on multi-file // EXTRA_SOURCES: tests)
        mixed_status: Dict[str, str] = {}
        if mixed_opt and tc.extra_sources and not golden.compile_only:
            mix_configs = [
                ("main_O0_extra_O3", "-O0", "-O3"),
                ("main_O3_extra_O0", "-O3", "-O0"),
            ]
            for tag, main_opt, extra_opt in mix_configs:
                mdir = os.path.join(td, tag)
                os.makedirs(mdir, exist_ok=True)
                main_o = os.path.join(mdir, "main.o")
                main_flags = effective_flags_for_case(
                    tc, compiler, compiler_bin, cli_std_flag=cli_std_flag, opt_flag=main_opt
                )
                cm = run_with_daemon(
                    daemon_pool,
                    compiler,
                    timeout_s,
                    timeout_ms,
                    lambda sock, f=main_flags, o=main_o: build_compile_cmd(
                        compiler=compiler,
                        compiler_bin=compiler_bin,
                        sources=[tc.src_path],
                        out_path=o,
                        include_dirs=tc.include_dirs,
                        flags=f,
                        compile_only=True,
                        verify=verify,
                        timeout_ms=timeout_ms,
                        daemon_sock=sock,
                        link_math=False,
                    ),
                )
                if cm.timed_out or (is_gpucc(compiler) and cm.returncode == 124):
                    mixed_status[tag] = "COMPILE_TIMEOUT"
                    if not first_fail_status:
                        first_fail_status = "TIMEOUT"
                        first_fail_cat = f"MIXED_TIMEOUT@{tag}"
                        first_fail_reason = f"mixed-opt ({tag}) main compile timeout"
                    continue
                if cm.returncode != 0 or not os.path.exists(main_o):
                    cat, msg = classify_compile_failure(cm.returncode, cm.stdout, cm.stderr, verify)
                    mixed_status[tag] = cat
                    if not first_fail_status:
                        first_fail_status = "FAIL"
                        first_fail_cat = f"MIXED_{cat}@{tag}"
                        first_fail_reason = f"mixed-opt ({tag}) main: {msg}"
                    continue

                obj_list = [Path(main_o)]
                extra_failed = False
                extra_flags = effective_flags_for_case(
                    tc, compiler, compiler_bin, cli_std_flag=cli_std_flag, opt_flag=extra_opt
                )
                for e_idx, esrc in enumerate(tc.extra_sources):
                    eo = os.path.join(mdir, f"extra_{e_idx}.o")
                    ce = run_with_daemon(
                        daemon_pool,
                        compiler,
                        timeout_s,
                        timeout_ms,
                        lambda sock, s=esrc, f=extra_flags, o=eo: build_compile_cmd(
                            compiler=compiler,
                            compiler_bin=compiler_bin,
                            sources=[s],
                            out_path=o,
                            include_dirs=tc.include_dirs,
                            flags=f,
                            compile_only=True,
                            verify=verify,
                            timeout_ms=timeout_ms,
                            daemon_sock=sock,
                            link_math=False,
                        ),
                    )
                    if ce.timed_out or (is_gpucc(compiler) and ce.returncode == 124):
                        mixed_status[tag] = "COMPILE_TIMEOUT"
                        if not first_fail_status:
                            first_fail_status = "TIMEOUT"
                            first_fail_cat = f"MIXED_TIMEOUT@{tag}"
                            first_fail_reason = f"mixed-opt ({tag}) extra {esrc.name} timeout"
                        extra_failed = True
                        break
                    if ce.returncode != 0 or not os.path.exists(eo):
                        cat, msg = classify_compile_failure(ce.returncode, ce.stdout, ce.stderr, verify)
                        mixed_status[tag] = cat
                        if not first_fail_status:
                            first_fail_status = "FAIL"
                            first_fail_cat = f"MIXED_{cat}@{tag}"
                            first_fail_reason = f"mixed-opt ({tag}) extra {esrc.name}: {msg}"
                        extra_failed = True
                        break
                    obj_list.append(Path(eo))

                if extra_failed:
                    continue

                mix_exe = os.path.join(mdir, "mixed.out")
                mix_run = os.path.join(mdir, "run")
                os.makedirs(mix_run, exist_ok=True)
                lr = run_with_daemon(
                    daemon_pool,
                    compiler,
                    timeout_s,
                    timeout_ms,
                    lambda sock, objs=obj_list, f=main_flags, o=mix_exe: build_compile_cmd(
                        compiler=compiler,
                        compiler_bin=compiler_bin,
                        sources=objs,
                        out_path=o,
                        include_dirs=(),
                        flags=f,
                        compile_only=False,
                        verify=verify,
                        timeout_ms=timeout_ms,
                        daemon_sock=sock,
                    ),
                )
                if lr.timed_out or lr.returncode != 0 or not os.path.exists(mix_exe):
                    mixed_status[tag] = "LINK_FAIL"
                    if not first_fail_status:
                        first_fail_status = "FAIL"
                        first_fail_cat = f"MIXED_LINK_FAIL@{tag}"
                        first_fail_reason = f"mixed-opt ({tag}) link failed: {first_err_line(lr.stderr or lr.stdout)}"
                    continue

                rr = run_proc([mix_exe], timeout=timeout_s, cwd=mix_run)
                if rr.timed_out:
                    mixed_status[tag] = "RUN_TIMEOUT"
                    if not first_fail_status:
                        first_fail_status = "TIMEOUT"
                        first_fail_cat = f"MIXED_RUN_TIMEOUT@{tag}"
                        first_fail_reason = f"mixed-opt ({tag}) execution timeout"
                    continue
                if rr.returncode != exp_rc or rr.stdout != exp_out:
                    mixed_status[tag] = "RUNTIME_MISMATCH"
                    if not first_fail_status:
                        first_fail_status = "FAIL"
                        first_fail_cat = f"MIXED_MISMATCH@{tag}"
                        first_fail_reason = (
                            f"mixed-opt ({tag}) got (rc={rr.returncode}, {len(rr.stdout)}B) "
                            f"!= expected (rc={exp_rc}, {len(exp_out)}B)"
                        )
                    continue
                mixed_status[tag] = "PASS"

        passed = not first_fail_status
        return OptCaseResult(
            test_id=tc.test_id,
            suite=tc.suite,
            category=tc.category,
            passed=passed,
            status="PASS" if passed else first_fail_status,
            failure_category="" if passed else first_fail_cat,
            reason="" if passed else first_fail_reason,
            elapsed_s=time.monotonic() - t0,
            per_opt=per_opt_status,
            mixed_opt=mixed_status,
            expected_rc=exp_rc,
            expected_stdout=exp_out,
            compile_only=golden.compile_only,
        )


# ---------------------------------------------------------------------------
# Multi-TU Batch Wave Equivalence Check (--batch-check)
# ---------------------------------------------------------------------------

@dataclass
class BatchWaveFailure:
    test_id: str
    opt_flag: str
    reason: str


def run_batch_wave_check(
    cases: Sequence[OptTestCase],
    case_results: Dict[str, OptCaseResult],
    compiler: str,
    compiler_bin: str,
    opt_levels: Sequence[str],
    verify: bool,
    timeout_s: float,
    daemon_pool: DaemonPool,
    cli_std_flag: Optional[str] = None,
    chunk_size: int = 24,
) -> Tuple[int, int, List[BatchWaveFailure]]:
    """
    Compile single-file executable tests in multi-TU batch waves (--outdir <tmp> -c)
    at -O2 and -O3, link every resulting .o, and verify output matches -O0 / golden.
    Catches GPU cross-TU shared-memory, arena, and constant-pool pollution!
    """
    single_cases = [
        tc
        for tc in cases
        if not tc.extra_sources
        and tc.test_id in case_results
        and not case_results[tc.test_id].compile_only
        and case_results[tc.test_id].passed
    ]
    if not single_cases:
        return 0, 0, []

    batch_opts = [fl for fl in opt_levels if fl in ("-O2", "-O3")]
    if not batch_opts:
        batch_opts = ["-O2", "-O3"]

    timeout_ms = max(4000, int(max(1.0, timeout_s * 2.0 - 2.0) * 1000))
    total_checks = 0
    passed_checks = 0
    failures: List[BatchWaveFailure] = []

    with tempfile.TemporaryDirectory(prefix="gpucc_opt_batch_") as btd:
        wave_id = 0
        for opt_fl in batch_opts:
            # Group by effective flags so -std=c11 / -std=c23 / -pthread stay homogeneous per wave
            groups: Dict[Tuple[str, ...], List[OptTestCase]] = defaultdict(list)
            for tc in single_cases:
                ef = tuple(
                    effective_flags_for_case(
                        tc, compiler, compiler_bin, cli_std_flag=cli_std_flag, opt_flag=opt_fl
                    )
                )
                groups[ef].append(tc)

            for fkey, grp in groups.items():
                grp_flags = list(fkey)
                has_pthread = "-pthread" in grp_flags or "-lpthread" in grp_flags

                # For gcc/clang (no --outdir, outputs <stem>.o in cwd), split sub-chunks so stems are unique
                sub_chunks: List[List[OptTestCase]] = []
                if is_gpucc(compiler):
                    for start in range(0, len(grp), chunk_size):
                        sub_chunks.append(grp[start : start + chunk_size])
                else:
                    cur_chunk: List[OptTestCase] = []
                    cur_stems: Set[str] = set()
                    for tc in grp:
                        st = tc.src_path.stem
                        if len(cur_chunk) >= chunk_size or st in cur_stems:
                            sub_chunks.append(cur_chunk)
                            cur_chunk = []
                            cur_stems = set()
                        cur_chunk.append(tc)
                        cur_stems.add(st)
                    if cur_chunk:
                        sub_chunks.append(cur_chunk)

                for chunk in sub_chunks:
                    out_dir = os.path.join(btd, f"wave_{wave_id}_{opt_label(opt_fl)}")
                    wave_id += 1
                    os.makedirs(out_dir, exist_ok=True)

                    inc_dirs: List[str] = []
                    inc_seen: Set[str] = set()
                    for tc in chunk:
                        for inc in tc.include_dirs:
                            sinc = str(inc)
                            if sinc not in inc_seen:
                                inc_seen.add(sinc)
                                inc_dirs.append(sinc)

                    if is_gpucc(compiler):
                        def _build_wave(sock: Optional[str]) -> List[str]:
                            c = [compiler_bin]
                            if compiler == "gpucc-client" and sock:
                                c.extend(["--daemon-sock", sock])
                            c.extend(["--timeout-ms", str(timeout_ms)])
                            if verify:
                                c.append("--verify")
                            for sinc in inc_dirs:
                                c.append(f"-I{sinc}")
                            c.extend(grp_flags)
                            c.extend(["--outdir", out_dir, "-c"])
                            for tc_item in chunk:
                                c.append(str(tc_item.src_path))
                            return c

                        br = run_with_daemon(
                            daemon_pool,
                            compiler,
                            max(timeout_s * 2.0, 30.0),
                            timeout_ms,
                            _build_wave,
                        )
                    else:
                        has_std = any(f.startswith("-std=") for f in grp_flags)
                        cmd = [compiler_bin]
                        if not has_std:
                            cmd.append("-std=gnu99")
                        cmd.append("-w")
                        for sinc in inc_dirs:
                            cmd.append(f"-I{sinc}")
                        cmd.extend(grp_flags)
                        cmd.append("-c")
                        for tc_item in chunk:
                            cmd.append(str(tc_item.src_path))
                        br = run_proc(cmd, timeout=max(timeout_s * 2.0, 30.0), cwd=out_dir)

                    if br.timed_out or br.returncode != 0:
                        msg = (
                            "batch wave compile timeout"
                            if br.timed_out
                            else f"batch wave exit {br.returncode}: {first_err_line(br.stderr or br.stdout)}"
                        )
                        for tc in chunk:
                            total_checks += 1
                            failures.append(BatchWaveFailure(tc.test_id, opt_fl, msg))
                        continue

                    # Match exact wave_runner.cpp per-stem collision rule:
                    # stem_counts[stem] > 1 -> "%04u_<stem>.o" else "<stem>.o"
                    stem_counts = Counter(tc.src_path.stem for tc in chunk)
                    linker_driver = "clang" if compiler == "clang" else "gcc"

                    for idx, tc in enumerate(chunk):
                        total_checks += 1
                        st = tc.src_path.stem
                        if is_gpucc(compiler) and stem_counts[st] > 1:
                            obj_name = f"{idx:04d}_{st}.o"
                        else:
                            obj_name = f"{st}.o"
                        obj_path = os.path.join(out_dir, obj_name)
                        if not os.path.isfile(obj_path):
                            failures.append(
                                BatchWaveFailure(tc.test_id, opt_fl, f"missing batch object {obj_name}")
                            )
                            continue

                        exe_path = os.path.join(out_dir, f"exe_{idx}.out")
                        run_dir = os.path.join(out_dir, f"run_{idx}")
                        os.makedirs(run_dir, exist_ok=True)
                        link_cmd = (
                            [linker_driver, obj_path]
                            + (["-pthread"] if has_pthread else [])
                            + ["-lm", "-o", exe_path]
                        )
                        lr = run_proc(link_cmd, timeout=timeout_s)
                        if lr.timed_out or lr.returncode != 0 or not os.path.isfile(exe_path):
                            failures.append(
                                BatchWaveFailure(
                                    tc.test_id,
                                    opt_fl,
                                    f"batch object link failed: {first_err_line(lr.stderr or lr.stdout)}",
                                )
                            )
                            continue

                        rr = run_proc([exe_path], timeout=timeout_s, cwd=run_dir)
                        if rr.timed_out:
                            failures.append(BatchWaveFailure(tc.test_id, opt_fl, "batch binary exec timeout"))
                            continue

                        ref_res = case_results[tc.test_id]
                        if rr.returncode != ref_res.expected_rc or rr.stdout != ref_res.expected_stdout:
                            failures.append(
                                BatchWaveFailure(
                                    tc.test_id,
                                    opt_fl,
                                    f"batch output (rc={rr.returncode}, {len(rr.stdout)}B) "
                                    f"!= baseline (rc={ref_res.expected_rc}, {len(ref_res.expected_stdout)}B)",
                                )
                            )
                            continue

                        passed_checks += 1

    return passed_checks, total_checks, failures


# ---------------------------------------------------------------------------
# White-Box IR & x86-64 Disassembly Parser & Quantitative Metric Scorer
# ---------------------------------------------------------------------------

@dataclass
class FuncIRInfo:
    name: str
    raw_text: str = ""
    live_text: str = ""
    ir_ops: int = 0
    ir_nops: int = 0
    ir_mem_ops: int = 0
    ir_calls: int = 0
    ir_idiv: int = 0
    ir_imul: int = 0
    ir_branches: int = 0
    ir_stack_bytes: int = 0


@dataclass
class FuncAsmInfo:
    name: str
    att_text: str = ""
    intel_text: str = ""
    text_bytes: int = 0
    x86_insns: int = 0
    mem_ops: int = 0
    calls: int = 0
    idiv: int = 0
    imul: int = 0
    push: int = 0
    pop: int = 0
    stack_bytes: int = 0


@dataclass
class CombinedMetrics:
    ir_ops: int = 0
    ir_mem_ops: int = 0
    ir_calls: int = 0
    ir_idiv: int = 0
    ir_imul: int = 0
    ir_branches: int = 0
    text_bytes: int = 0
    x86_insns: int = 0
    mem_ops: int = 0
    calls: int = 0
    idiv: int = 0
    imul: int = 0
    push: int = 0
    pop: int = 0
    stack_bytes: int = 0

    def get_metric(self, key: str) -> Optional[int]:
        aliases = {
            "ir_ops": self.ir_ops,
            "live_ir": self.ir_ops,
            "live_ir_ops": self.ir_ops,
            "ir_mem_ops": self.ir_mem_ops,
            "ir_calls": self.ir_calls,
            "ir_idiv": self.ir_idiv,
            "ir_imul": self.ir_imul,
            "ir_branches": self.ir_branches,
            "text_bytes": self.text_bytes,
            "code_bytes": self.text_bytes,
            "size_bytes": self.text_bytes,
            "x86_insns": self.x86_insns,
            "asm_insns": self.x86_insns,
            "insns": self.x86_insns,
            "mem_ops": self.mem_ops,
            "calls": self.calls,
            "idiv": self.idiv,
            "imul": self.imul,
            "push": self.push,
            "pushes": self.push,
            "pop": self.pop,
            "pops": self.pop,
            "stack_bytes": self.stack_bytes,
        }
        return aliases.get(key)


_IR_FUNC_HDR_RE = re.compile(
    r"^===\s+FUNC\s+(\S+)\s+\(tu=(\d+)\s+ir_len=(\d+)\s+callee_mask=0x([0-9a-fA-F]+)\)\s+===\s*$"
)
_IR_OP_LINE_RE = re.compile(
    r"^\s*(\d+):\s+(IR_[A-Z0-9_]+)\s+r1=(\d+)\s+r2=(\d+)\s+flags=0x([0-9a-fA-F]+)\s+aux=(\d+)\s+imm=0x([0-9a-fA-F]+)\s*$"
)


def parse_gpucc_ir_dump(ir_stdout: str) -> Dict[str, FuncIRInfo]:
    funcs: Dict[str, FuncIRInfo] = {}
    cur: Optional[FuncIRInfo] = None
    raw_lines: List[str] = []
    live_lines: List[str] = []

    def _flush() -> None:
        nonlocal cur, raw_lines, live_lines
        if cur is not None:
            cur.raw_text = "\n".join(raw_lines)
            cur.live_text = "\n".join(live_lines)
            funcs[cur.name] = cur
        cur = None
        raw_lines = []
        live_lines = []

    for line in ir_stdout.splitlines():
        m_hdr = _IR_FUNC_HDR_RE.match(line)
        if m_hdr:
            _flush()
            cur = FuncIRInfo(name=m_hdr.group(1))
            raw_lines.append(line)
            live_lines.append(line)
            continue
        if cur is None:
            continue
        m_op = _IR_OP_LINE_RE.match(line)
        if not m_op:
            continue
        raw_lines.append(line)
        op = m_op.group(2)
        imm = int(m_op.group(7), 16)
        if op == "IR_NOP":
            cur.ir_nops += 1
            continue
        live_lines.append(line)
        cur.ir_ops += 1
        if op in IR_MEM_OPCODES:
            cur.ir_mem_ops += 1
        if op in IR_CALL_OPCODES:
            cur.ir_calls += 1
        if op in IR_IDIV_OPCODES:
            cur.ir_idiv += 1
        if op in IR_IMUL_OPCODES:
            cur.ir_imul += 1
        if op in IR_BRANCH_OPCODES:
            cur.ir_branches += 1
        if op == "IR_PROLOGUE_SUB_RSP":
            cur.ir_stack_bytes += imm

    _flush()
    return funcs


def parse_elf64_func_sizes_and_text_bytes(obj_path: str) -> Tuple[Dict[str, Tuple[int, int]], int]:
    """
    Directly parse ELF64 relocatable .o section headers & .symtab to obtain:
      - per-function (st_value, st_size) for STT_FUNC symbols (st_size may be 0 on gpucc)
      - total .text section byte size
    """
    func_bounds: Dict[str, Tuple[int, int]] = {}
    text_sec_bytes = 0
    try:
        data = Path(obj_path).read_bytes()
    except OSError:
        return func_bounds, 0
    if len(data) < 64 or data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        return func_bounds, 0

    e_shoff = struct.unpack_from("<Q", data, 40)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 58)
    if e_shoff == 0 or e_shnum == 0 or e_shoff + e_shentsize * e_shnum > len(data):
        return func_bounds, 0

    shdrs = []
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        sh_name, sh_type, sh_flags, sh_addr, sh_offset, sh_size, sh_link, sh_info, sh_align, sh_entsize = (
            struct.unpack_from("<IIQQQQIIQQ", data, off)
        )
        shdrs.append((sh_name, sh_type, sh_flags, sh_offset, sh_size, sh_link, sh_entsize))

    shstr = b""
    if e_shstrndx < e_shnum:
        _, _, _, s_off, s_sz, _, _ = shdrs[e_shstrndx]
        if s_off + s_sz <= len(data):
            shstr = data[s_off : s_off + s_sz]

    for sh_name, sh_type, sh_flags, sh_offset, sh_size, sh_link, sh_entsize in shdrs:
        sec_name = ""
        if sh_name < len(shstr):
            nul = shstr.find(b"\x00", sh_name)
            sec_name = shstr[sh_name : (nul if nul != -1 else len(shstr))].decode("utf-8", "replace")
        if sec_name == ".text":
            text_sec_bytes += sh_size
        # SHT_SYMTAB == 2
        if sh_type == 2 and sh_entsize >= 24 and sh_link < e_shnum and sh_offset + sh_size <= len(data):
            _, _, _, str_off, str_sz, _, _ = shdrs[sh_link]
            if str_off + str_sz > len(data):
                continue
            strtab = data[str_off : str_off + str_sz]
            n_syms = sh_size // sh_entsize
            for si in range(n_syms):
                soff = sh_offset + si * sh_entsize
                st_name, st_info, _, st_shndx, st_value, st_size = struct.unpack_from("<IBBHQQ", data, soff)
                st_type = st_info & 0xF
                # STT_FUNC == 2 or defined in executable section
                if st_shndx == 0 or st_name >= len(strtab):
                    continue
                nul = strtab.find(b"\x00", st_name)
                sym_name = strtab[st_name : (nul if nul != -1 else len(strtab))].decode("utf-8", "replace")
                if sym_name and st_type == 2:
                    func_bounds[sym_name] = (st_value, st_size)

    return func_bounds, text_sec_bytes


_OBJDUMP_FUNC_RE = re.compile(r"^([0-9a-fA-F]+)\s+<([^+>]+)>:\s*$")
_OBJDUMP_INSN_RE = re.compile(
    r"^\s*([0-9a-fA-F]+):\t([0-9a-fA-F]{2}(?: [0-9a-fA-F]{2})*)\s*\t\s*(.+?)\s*$"
)
_OBJDUMP_CONT_RE = re.compile(r"^\s*([0-9a-fA-F]+):\t([0-9a-fA-F]{2}(?: [0-9a-fA-F]{2})*)\s*$")
_OBJDUMP_RELOC_RE = re.compile(r"^\s*([0-9a-fA-F]+):\s+(R_[A-Z0-9_]+)\s+(.+?)\s*$")
_INTEL_SUB_RSP_RE = re.compile(r"^sub\s+rsp\s*,\s*(0x[0-9a-fA-F]+|\d+)\b", re.IGNORECASE)
_ATT_SUB_RSP_RE = re.compile(r"^sub[q]?\s+\$(0x[0-9a-fA-F]+|\d+)\s*,\s*%rsp\b", re.IGNORECASE)


@dataclass
class _RawDisasmEntry:
    kind: str  # "insn", "reloc", "ellipsis"
    addr: int
    end_addr: int
    raw_hex: str
    text: str


def _parse_objdump_raw(disasm_out: str, func_bounds: Dict[str, Tuple[int, int]]) -> Dict[str, Tuple[int, List[_RawDisasmEntry]]]:
    """
    Parse `objdump -dr` output into per-function instruction/reloc entries,
    stripping trailing inter-function zero-alignment padding (`00 00` -> `add %al,(%rax)` + `...`).
    """
    raw_funcs: Dict[str, Tuple[int, List[_RawDisasmEntry]]] = {}
    cur_name: Optional[str] = None
    cur_start = 0
    cur_entries: List[_RawDisasmEntry] = []

    def _finalize() -> None:
        nonlocal cur_name, cur_start, cur_entries
        if cur_name is None:
            return
        # 1. If ELF .symtab gave explicit non-zero st_size, bound to [st_value, st_value + st_size)
        bounds = func_bounds.get(cur_name)
        if bounds is not None and bounds[1] > 0:
            limit_addr = bounds[0] + bounds[1]
            cur_entries = [e for e in cur_entries if e.addr < limit_addr]

        # 2. Strip trailing inter-function 0x00 alignment padding (00 00 `add %al,(%rax)` / `...`)
        while cur_entries:
            last = cur_entries[-1]
            if last.kind == "ellipsis":
                cur_entries.pop()
                continue
            if last.kind == "insn" and last.raw_hex in ("00 00", "00") and last.text.lstrip().startswith("add"):
                cur_entries.pop()
                continue
            break

        raw_funcs[cur_name] = (cur_start, cur_entries)
        cur_name = None
        cur_start = 0
        cur_entries = []

    for line in disasm_out.splitlines():
        m_fn = _OBJDUMP_FUNC_RE.match(line)
        if m_fn:
            _finalize()
            cur_start = int(m_fn.group(1), 16)
            cur_name = m_fn.group(2)
            continue
        if cur_name is None:
            continue
        if line.strip() == "...":
            cur_entries.append(_RawDisasmEntry("ellipsis", cur_start, cur_start, "", "..."))
            continue
        m_rel = _OBJDUMP_RELOC_RE.match(line)
        if m_rel:
            r_addr = int(m_rel.group(1), 16)
            cur_entries.append(
                _RawDisasmEntry("reloc", r_addr, r_addr, "", f"{m_rel.group(1)}: {m_rel.group(2)}\t{m_rel.group(3)}")
            )
            continue
        m_ins = _OBJDUMP_INSN_RE.match(line)
        if m_ins:
            i_addr = int(m_ins.group(1), 16)
            raw_hex = m_ins.group(2).strip()
            n_bytes = len(raw_hex.split())
            cur_entries.append(_RawDisasmEntry("insn", i_addr, i_addr + n_bytes, raw_hex, m_ins.group(3)))
            continue
        m_cont = _OBJDUMP_CONT_RE.match(line)
        if m_cont and cur_entries:
            c_addr = int(m_cont.group(1), 16)
            c_bytes = len(m_cont.group(2).strip().split())
            # Extend previous instruction's end_addr for >7-byte instructions
            for prev in reversed(cur_entries):
                if prev.kind == "insn":
                    prev.end_addr = max(prev.end_addr, c_addr + c_bytes)
                    break

    _finalize()
    return raw_funcs


def _format_clean_disasm(fn_name: str, start_addr: int, entries: Sequence[_RawDisasmEntry]) -> str:
    _ = (fn_name, start_addr)
    lines: List[str] = []
    for idx, e in enumerate(entries):
        if e.kind == "insn":
            # Strip objdump `<cur_fn+0x...>` branch annotations so function names like
            # `opt_inline_caller` don't false-match `ASM-NOT: call`, while preserving
            # relocation target hints from the following reloc entry!
            clean_txt = re.sub(r"\s*<[^>]+>", "", e.text)
            reloc_sym = ""
            if idx + 1 < len(entries) and entries[idx + 1].kind == "reloc":
                rel_parts = entries[idx + 1].text.split("\t", 1)
                if len(rel_parts) == 2:
                    reloc_sym = f"  # {rel_parts[1]}"
            lines.append(f"  {e.addr:x}:\t{clean_txt}{reloc_sym}")
        elif e.kind == "reloc":
            lines.append(f"\t\t\t{e.text}")
    return "\n".join(lines)


def _extract_mnemonic(insn_text: str) -> str:
    parts = insn_text.strip().split()
    if not parts:
        return ""
    idx = 0
    prefixes = {"lock", "rep", "repe", "repz", "repne", "repnz", "data16", "rex64", "cs", "ds", "es", "fs", "gs", "ss", "bnd"}
    while idx + 1 < len(parts) and parts[idx].lower() in prefixes:
        idx += 1
    return parts[idx].lower()


def extract_obj_asm_info(obj_path: str, timeout_s: float = 10.0) -> Tuple[Dict[str, FuncAsmInfo], int]:
    func_bounds, text_sec_bytes = parse_elf64_func_sizes_and_text_bytes(obj_path)
    att_res = run_proc(["objdump", "-dr", obj_path], timeout=timeout_s)
    intel_res = run_proc(["objdump", "-dr", "-M", "intel", obj_path], timeout=timeout_s)
    if att_res.returncode != 0 or intel_res.returncode != 0:
        return {}, text_sec_bytes

    att_map = _parse_objdump_raw(att_res.stdout.decode("utf-8", "replace"), func_bounds)
    intel_map = _parse_objdump_raw(intel_res.stdout.decode("utf-8", "replace"), func_bounds)

    all_names = list(dict.fromkeys(list(att_map.keys()) + list(intel_map.keys())))
    out: Dict[str, FuncAsmInfo] = {}

    for fn in all_names:
        att_start, att_entries = att_map.get(fn, (0, []))
        intel_start, intel_entries = intel_map.get(fn, (att_start, []))
        info = FuncAsmInfo(
            name=fn,
            att_text=_format_clean_disasm(fn, att_start, att_entries),
            intel_text=_format_clean_disasm(fn, intel_start, intel_entries),
        )

        insns_intel = [e for e in intel_entries if e.kind == "insn"]
        insns_att = [e for e in att_entries if e.kind == "insn"]
        use_insns = insns_intel if insns_intel else insns_att
        start_addr = intel_start if insns_intel else att_start

        if use_insns:
            info.text_bytes = max(0, use_insns[-1].end_addr - start_addr)
        bounds = func_bounds.get(fn)
        if bounds is not None and bounds[1] > 0:
            info.text_bytes = bounds[1]

        for e in use_insns:
            txt = e.text.strip()
            mnem = _extract_mnemonic(txt)
            if not mnem:
                continue
            info.x86_insns += 1
            if mnem.startswith("call"):
                info.calls += 1
            if mnem in X86_IDIV_MNEMS:
                info.idiv += 1
            if mnem in X86_IMUL_MNEMS:
                info.imul += 1
            if mnem in X86_PUSH_MNEMS:
                info.push += 1
            if mnem in X86_POP_MNEMS:
                info.pop += 1

            # Explicit memory load/store instruction detection (excluding lea*, nop*, prefetch*, push/pop/call/ret)
            is_non_mem_addr = mnem.startswith("lea") or mnem.startswith("nop") or mnem.startswith("prefetch")
            if not is_non_mem_addr:
                if mnem in X86_STRING_MEM_MNEMS:
                    info.mem_ops += 1
                elif insns_intel and ("[" in txt or "PTR" in txt):
                    info.mem_ops += 1
                elif not insns_intel and ("(" in txt or "%fs:" in txt or "%gs:" in txt) and not mnem.startswith("call") and not mnem.startswith("j"):
                    info.mem_ops += 1

            m_sub = _INTEL_SUB_RSP_RE.match(txt) if insns_intel else _ATT_SUB_RSP_RE.match(txt)
            if m_sub:
                info.stack_bytes += int(m_sub.group(1), 0)

        out[fn] = info

    return out, text_sec_bytes


# ---------------------------------------------------------------------------
# Transform Directives Parsing & Evaluation
# ---------------------------------------------------------------------------

@dataclass
class TransformDirective:
    tier: str  # "BASELINE" or "TARGET"
    level: str  # "O0", "O1", "O2", "O3", "Os", "Ofast", "Og"
    kind: str  # "IR", "IR-NOT", "ASM", "ASM-NOT", "METRIC"
    expr: str
    lineno: int
    target_funcs: Optional[List[str]] = None


@dataclass
class TransformSpec:
    src_path: Path
    rel_path: str
    passes: List[str]
    explicit_funcs: List[str]
    directives: List[TransformDirective]
    per_file_flags: List[str]
    include_dirs: List[Path]


def parse_transform_spec(src_path: Path, base_dir: Path) -> TransformSpec:
    passes: List[str] = []
    explicit_funcs: List[str] = []
    directives: List[TransformDirective] = []
    current_funcs: Optional[List[str]] = None
    seen_opt_func = False

    flags, _, _, _, _ = parse_c_file_metadata(src_path, default_std="-std=c17")

    with open(src_path, "r", encoding="utf-8", errors="replace") as f:
        for lineno, line in enumerate(f, 1):
            mp = OPT_PASS_RE.match(line)
            if mp:
                for p in re.split(r"[,;\s]+", mp.group(1).strip()):
                    if p and p not in passes:
                        passes.append(p)
                continue
            mf = OPT_FUNC_RE.match(line)
            if mf:
                fns = [x.strip() for x in re.split(r"[,;\s]+", mf.group(1).strip()) if x.strip()]
                if fns:
                    for fn in fns:
                        if fn not in explicit_funcs:
                            explicit_funcs.append(fn)
                    # Back-fill header directives that appeared above the first OPT-FUNC:
                    if not seen_opt_func:
                        for d in directives:
                            if d.target_funcs is None:
                                d.target_funcs = list(fns)
                    seen_opt_func = True
                    current_funcs = list(fns)
                continue
            md = OPT_DIRECTIVE_RE.match(line)
            if md:
                tier, lvl, kind, expr = md.group(1), md.group(2), md.group(3), md.group(4).strip()
                directives.append(
                    TransformDirective(
                        tier=tier,
                        level=lvl,
                        kind=kind,
                        expr=expr,
                        lineno=lineno,
                        target_funcs=list(current_funcs) if current_funcs is not None else None,
                    )
                )

    if not passes:
        passes = [src_path.stem]

    try:
        rel = src_path.relative_to(base_dir).as_posix()
    except ValueError:
        rel = src_path.name

    inc_dirs = [src_path.parent]
    if base_dir.is_dir() and base_dir not in inc_dirs:
        inc_dirs.append(base_dir)

    return TransformSpec(
        src_path=src_path,
        rel_path=rel,
        passes=passes,
        explicit_funcs=explicit_funcs,
        directives=directives,
        per_file_flags=flags,
        include_dirs=inc_dirs,
    )


_METRIC_SLUG_RE = re.compile(
    r"^([a-zA-Z0-9_]+)_(lt|le|eq|ne|gt|ge)_(o0|o1|o2|o3|os|ofast|og|\d+)$",
    re.IGNORECASE,
)
_METRIC_INFIX_RE = re.compile(
    r"^([a-zA-Z0-9_]+)\s*(<=|>=|==|!=|<|>)\s*(o0|o1|o2|o3|os|ofast|og|\d+)(?:\s*\*\s*([0-9.]+))?$",
    re.IGNORECASE,
)


def _normalize_level_key(raw: str) -> str:
    low = raw.lower()
    mapping = {
        "o0": "O0",
        "o1": "O1",
        "o2": "O2",
        "o3": "O3",
        "os": "Os",
        "ofast": "Ofast",
        "og": "Og",
    }
    return mapping.get(low, raw)


def evaluate_metric_predicate(
    expr: str,
    level: str,
    metrics_by_level: Dict[str, CombinedMetrics],
    has_gpucc_ir: bool,
) -> Tuple[str, str]:
    """
    Evaluate metric predicate(s) like `ir_ops_lt_o0`, `x86_insns_lt_o0`,
    `mem_ops_lt_o0`, `stack_bytes_le_o0`, `calls_eq_0`, `idiv_eq_0`, or `x86_insns < o0`.
    Returns (status, detail) where status in {"PASS", "FAIL", "SKIP"}.
    """
    clauses = [c.strip() for c in re.split(r"(?:&&|,|;)", expr) if c.strip()]
    if not clauses:
        return "FAIL", f"empty metric expression '{expr}'"

    cur_m = metrics_by_level.get(level)
    if cur_m is None:
        return "FAIL", f"missing metrics for level {level}"

    cmp_ops = {
        "lt": ("<", lambda a, b: a < b),
        "<": ("<", lambda a, b: a < b),
        "le": ("<=", lambda a, b: a <= b),
        "<=": ("<=", lambda a, b: a <= b),
        "eq": ("==", lambda a, b: a == b),
        "==": ("==", lambda a, b: a == b),
        "ne": ("!=", lambda a, b: a != b),
        "!=": ("!=", lambda a, b: a != b),
        "gt": (">", lambda a, b: a > b),
        ">": (">", lambda a, b: a > b),
        "ge": (">=", lambda a, b: a >= b),
        ">=": (">=", lambda a, b: a >= b),
    }

    details: List[str] = []
    skipped_all = True

    for clause in clauses:
        scale = 1.0
        m_slug = _METRIC_SLUG_RE.match(clause)
        if m_slug:
            m_name, op_tok, rhs_tok = m_slug.group(1).lower(), m_slug.group(2).lower(), m_slug.group(3)
        else:
            m_inf = _METRIC_INFIX_RE.match(clause)
            if not m_inf:
                return "FAIL", f"invalid metric predicate syntax '{clause}'"
            m_name, op_tok, rhs_tok = m_inf.group(1).lower(), m_inf.group(2), m_inf.group(3)
            if m_inf.group(4):
                scale = float(m_inf.group(4))

        if (m_name.startswith("ir_") or m_name in ("live_ir", "live_ir_ops")) and not has_gpucc_ir:
            details.append(f"{clause}: SKIP (non-gpucc compiler has no gpucc IR)")
            continue

        skipped_all = False
        lhs_val = cur_m.get_metric(m_name)
        if lhs_val is None:
            return "FAIL", f"unknown metric '{m_name}' in '{clause}'"

        if rhs_tok.isdigit():
            rhs_val: float = float(int(rhs_tok)) * scale
            rhs_desc = str(int(rhs_val)) if scale == 1.0 else f"{rhs_val:.2f}"
        else:
            ref_lvl = _normalize_level_key(rhs_tok)
            ref_m = metrics_by_level.get(ref_lvl)
            if ref_m is None:
                return "FAIL", f"missing reference level '{ref_lvl}' in '{clause}'"
            ref_raw = ref_m.get_metric(m_name)
            assert ref_raw is not None
            rhs_val = float(ref_raw) * scale
            rhs_desc = f"{ref_lvl}({ref_raw})" if scale == 1.0 else f"{ref_lvl}({ref_raw})*{scale}"

        sym, fn = cmp_ops[op_tok]
        ok = fn(float(lhs_val), rhs_val)
        desc = f"{m_name}@{level}={lhs_val} {sym} {rhs_desc}"
        if not ok:
            return "FAIL", f"failed '{clause}' ({desc})"
        details.append(desc)

    if skipped_all:
        return "SKIP", "; ".join(details)
    return "PASS", "; ".join(details)


def _compile_directive_regex(pattern: str) -> re.Pattern:
    p = pattern.strip()
    if p.startswith("{{") and p.endswith("}}") and len(p) >= 4:
        p = p[2:-2]
    elif re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", p):
        p = rf"\b{re.escape(p)}\b"
    return re.compile(p, re.MULTILINE)


def _match_asm_directive(kind: str, regex: re.Pattern, att_text: str, intel_text: str, raw_pat: str) -> Tuple[bool, str]:
    """
    Evaluate ASM / ASM-NOT regex cleanly across AT&T and Intel disassemblies from
    `objdump -dr --no-show-raw-insn` equivalent formatted blocks.
    """
    uses_att_syntax = bool(re.search(r"%[a-z0-9]+|\\\$|\(\s*%", raw_pat))
    uses_intel_syntax = bool(re.search(r"\bPTR\b|\\\[[a-z0-9]", raw_pat))

    if kind == "ASM":
        if uses_att_syntax and not uses_intel_syntax:
            ok = bool(regex.search(att_text))
        elif uses_intel_syntax and not uses_att_syntax:
            ok = bool(regex.search(intel_text))
        else:
            ok = bool(regex.search(att_text) or regex.search(intel_text))
        return ok, ("" if ok else f"ASM pattern '{raw_pat}' not found")
    else:  # ASM-NOT
        if uses_att_syntax and not uses_intel_syntax:
            m = regex.search(att_text)
        elif uses_intel_syntax and not uses_att_syntax:
            m = regex.search(intel_text)
        else:
            m = regex.search(att_text)
        if m:
            hit_line = m.group(0).strip().replace("\t", " ")[:100]
            return False, f"ASM-NOT matched forbidden '{raw_pat}' ('{hit_line}')"
        return True, ""


@dataclass
class DirectiveEvalResult:
    tier: str
    level: str
    kind: str
    expr: str
    lineno: int
    status: str  # "PASS", "FAIL", "SKIP"
    detail: str = ""


@dataclass
class TransformFileReport:
    rel_path: str
    passes: List[str]
    analyzed_funcs: List[str]
    metrics_by_level: Dict[str, CombinedMetrics]
    baseline_status: str  # "PASS", "FAIL", "N/A"
    baseline_passed: int
    baseline_total: int
    target_o2_status: str  # "ACTIVE", "PENDING", "N/A"
    target_o2_passed: int
    target_o2_total: int
    target_o3_status: str  # "ACTIVE", "PENDING", "N/A"
    target_o3_passed: int
    target_o3_total: int
    directive_results: List[DirectiveEvalResult]
    compile_error: str = ""


def combine_func_metrics(
    target_funcs: Sequence[str],
    ir_map: Dict[str, FuncIRInfo],
    asm_map: Dict[str, FuncAsmInfo],
) -> Tuple[CombinedMetrics, str, str, str]:
    cm = CombinedMetrics()
    ir_blocks: List[str] = []
    att_blocks: List[str] = []
    intel_blocks: List[str] = []

    for fn in target_funcs:
        fi = ir_map.get(fn)
        if fi is not None:
            cm.ir_ops += fi.ir_ops
            cm.ir_mem_ops += fi.ir_mem_ops
            cm.ir_calls += fi.ir_calls
            cm.ir_idiv += fi.ir_idiv
            cm.ir_imul += fi.ir_imul
            cm.ir_branches += fi.ir_branches
            if fi.live_text:
                ir_blocks.append(fi.live_text)

        fa = asm_map.get(fn)
        if fa is not None:
            cm.text_bytes += fa.text_bytes
            cm.x86_insns += fa.x86_insns
            cm.mem_ops += fa.mem_ops
            cm.calls += fa.calls
            cm.idiv += fa.idiv
            cm.imul += fa.imul
            cm.push += fa.push
            cm.pop += fa.pop
            cm.stack_bytes += fa.stack_bytes
            if fa.att_text:
                att_blocks.append(fa.att_text)
            if fa.intel_text:
                intel_blocks.append(fa.intel_text)

    return cm, "\n".join(ir_blocks), "\n".join(att_blocks), "\n".join(intel_blocks)


def analyze_transform_file(
    spec: TransformSpec,
    compiler: str,
    compiler_bin: str,
    verify: bool,
    timeout_s: float,
    daemon_pool: DaemonPool,
    cli_std_flag: Optional[str] = None,
) -> TransformFileReport:
    has_gpucc_ir = is_gpucc(compiler)
    timeout_ms = max(2000, int(max(1.0, timeout_s - 2.0) * 1000))

    # Always analyze O0, O1, O2, O3 plus any extra level referenced by directives (e.g. Os/Ofast)
    levels: List[str] = ["O0", "O1", "O2", "O3"]
    for d in spec.directives:
        if d.level not in levels:
            levels.append(d.level)

    ir_by_lvl: Dict[str, Dict[str, FuncIRInfo]] = {}
    asm_by_lvl: Dict[str, Dict[str, FuncAsmInfo]] = {}

    base_flags = list(spec.per_file_flags)
    if cli_std_flag and not any(f.startswith("-std=") for f in base_flags):
        base_flags = [cli_std_flag] + base_flags
    base_flags = [f for f in base_flags if not OPT_FLAG_STRIP_RE.match(f)]

    with tempfile.TemporaryDirectory(prefix="gpucc_opt_xform_") as td:
        for lvl in levels:
            opt_fl = f"-{lvl}"
            obj_p = os.path.join(td, f"xform_{lvl}.o")
            lvl_flags = base_flags + [opt_fl]
            cr = run_with_daemon(
                daemon_pool,
                compiler,
                timeout_s,
                timeout_ms,
                lambda sock, f=lvl_flags, o=obj_p: build_compile_cmd(
                    compiler=compiler,
                    compiler_bin=compiler_bin,
                    sources=[spec.src_path],
                    out_path=o,
                    include_dirs=spec.include_dirs,
                    flags=f,
                    compile_only=True,
                    verify=verify,
                    timeout_ms=timeout_ms,
                    daemon_sock=sock,
                    dump_ir=has_gpucc_ir,
                    link_math=False,
                ),
            )
            if cr.timed_out or cr.returncode != 0 or not os.path.isfile(obj_p):
                msg = (
                    f"-{lvl} compile timeout"
                    if cr.timed_out
                    else f"-{lvl} compile failed (rc={cr.returncode}): {first_err_line(cr.stderr or cr.stdout)}"
                )
                return TransformFileReport(
                    rel_path=spec.rel_path,
                    passes=spec.passes,
                    analyzed_funcs=spec.explicit_funcs,
                    metrics_by_level={},
                    baseline_status="FAIL",
                    baseline_passed=0,
                    baseline_total=1,
                    target_o2_status="PENDING",
                    target_o2_passed=0,
                    target_o2_total=0,
                    target_o3_status="PENDING",
                    target_o3_passed=0,
                    target_o3_total=0,
                    directive_results=[],
                    compile_error=msg,
                )

            if has_gpucc_ir:
                ir_by_lvl[lvl] = parse_gpucc_ir_dump(cr.stdout.decode("utf-8", "replace"))
            else:
                ir_by_lvl[lvl] = {}

            asm_funcs, _ = extract_obj_asm_info(obj_p, timeout_s=min(10.0, timeout_s))
            asm_by_lvl[lvl] = asm_funcs

    # Determine default analyzed functions when OPT-FUNC is omitted: all non-main functions
    o0_all_funcs = list(
        dict.fromkeys(list(asm_by_lvl.get("O0", {}).keys()) + list(ir_by_lvl.get("O0", {}).keys()))
    )
    non_main_funcs = [fn for fn in o0_all_funcs if fn != "main"]
    default_funcs = non_main_funcs if non_main_funcs else o0_all_funcs
    summary_funcs = spec.explicit_funcs if spec.explicit_funcs else default_funcs

    summary_metrics_by_lvl: Dict[str, CombinedMetrics] = {}
    for lvl in levels:
        cm, _, _, _ = combine_func_metrics(summary_funcs, ir_by_lvl.get(lvl, {}), asm_by_lvl.get(lvl, {}))
        summary_metrics_by_lvl[lvl] = cm

    dir_results: List[DirectiveEvalResult] = []
    for d in spec.directives:
        t_funcs = d.target_funcs if d.target_funcs is not None else default_funcs
        # Build per-scope metrics across levels so scoped OPT-FUNC metric predicates inspect exact t_funcs
        scoped_metrics: Dict[str, CombinedMetrics] = {}
        scoped_ir_txt = ""
        scoped_att_txt = ""
        scoped_intel_txt = ""
        for lvl in levels:
            cm_s, ir_t, att_t, int_t = combine_func_metrics(
                t_funcs, ir_by_lvl.get(lvl, {}), asm_by_lvl.get(lvl, {})
            )
            scoped_metrics[lvl] = cm_s
            if lvl == d.level:
                scoped_ir_txt = ir_t
                scoped_att_txt = att_t
                scoped_intel_txt = int_t

        if d.kind in ("IR", "IR-NOT"):
            if not has_gpucc_ir:
                dir_results.append(
                    DirectiveEvalResult(d.tier, d.level, d.kind, d.expr, d.lineno, "SKIP", "gpucc IR only")
                )
                continue
            try:
                cre = _compile_directive_regex(d.expr)
            except re.error as exc:
                dir_results.append(
                    DirectiveEvalResult(d.tier, d.level, d.kind, d.expr, d.lineno, "FAIL", f"bad regex: {exc}")
                )
                continue
            m = cre.search(scoped_ir_txt)
            if d.kind == "IR":
                ok = m is not None
                det = "" if ok else f"IR pattern '{d.expr}' not found in {t_funcs} at -{d.level}"
            else:
                ok = m is None
                det = "" if ok else f"IR-NOT matched forbidden '{d.expr}' ('{m.group(0).strip()[:90]}') at -{d.level}"
            dir_results.append(
                DirectiveEvalResult(d.tier, d.level, d.kind, d.expr, d.lineno, "PASS" if ok else "FAIL", det)
            )

        elif d.kind in ("ASM", "ASM-NOT"):
            try:
                cre = _compile_directive_regex(d.expr)
            except re.error as exc:
                dir_results.append(
                    DirectiveEvalResult(d.tier, d.level, d.kind, d.expr, d.lineno, "FAIL", f"bad regex: {exc}")
                )
                continue
            ok, det = _match_asm_directive(d.kind, cre, scoped_att_txt, scoped_intel_txt, d.expr)
            if not ok:
                det = f"{det} in {t_funcs} at -{d.level}"
            dir_results.append(
                DirectiveEvalResult(d.tier, d.level, d.kind, d.expr, d.lineno, "PASS" if ok else "FAIL", det)
            )

        elif d.kind == "METRIC":
            st, det = evaluate_metric_predicate(d.expr, d.level, scoped_metrics, has_gpucc_ir)
            dir_results.append(DirectiveEvalResult(d.tier, d.level, d.kind, d.expr, d.lineno, st, det))

    base_evals = [r for r in dir_results if r.tier == "BASELINE" and r.status != "SKIP"]
    base_pass = sum(1 for r in base_evals if r.status == "PASS")
    base_tot = len(base_evals)
    if base_tot == 0:
        base_status = "N/A"
    elif base_pass == base_tot:
        base_status = "PASS"
    else:
        base_status = "FAIL"

    t_o2_evals = [r for r in dir_results if r.tier == "TARGET" and r.level == "O2" and r.status != "SKIP"]
    t_o2_pass = sum(1 for r in t_o2_evals if r.status == "PASS")
    t_o2_tot = len(t_o2_evals)
    t_o2_status = "N/A" if t_o2_tot == 0 else ("ACTIVE" if t_o2_pass == t_o2_tot else "PENDING")

    t_o3_evals = [r for r in dir_results if r.tier == "TARGET" and r.level != "O2" and r.status != "SKIP"]
    t_o3_pass = sum(1 for r in t_o3_evals if r.status == "PASS")
    t_o3_tot = len(t_o3_evals)
    t_o3_status = "N/A" if t_o3_tot == 0 else ("ACTIVE" if t_o3_pass == t_o3_tot else "PENDING")

    return TransformFileReport(
        rel_path=spec.rel_path,
        passes=spec.passes,
        analyzed_funcs=summary_funcs,
        metrics_by_level=summary_metrics_by_lvl,
        baseline_status=base_status,
        baseline_passed=base_pass,
        baseline_total=base_tot,
        target_o2_status=t_o2_status,
        target_o2_passed=t_o2_pass,
        target_o2_total=t_o2_tot,
        target_o3_status=t_o3_status,
        target_o3_passed=t_o3_pass,
        target_o3_total=t_o3_tot,
        directive_results=dir_results,
    )


def print_transform_scorecard(
    reports: Sequence[TransformFileReport],
    compiler: str,
    strict_target: bool,
    verbose: bool,
) -> Tuple[bool, Dict[str, Any]]:
    """Print per-pass quantitative -O0/-O1/-O2/-O3 table & directive scorecard."""
    has_ir = is_gpucc(compiler)
    print("\n" + "=" * 116)
    print(
        f"=== White-Box IR/x86-64 Transformation & Code-Quality Scorecard "
        f"(compiler={compiler}, strict_targets={strict_target}) ==="
    )
    print("=" * 116)
    hdr = (
        f"{'Pass / Test':<28} | "
        f"{'O0 (ir/x86/mem/call)':<21} | "
        f"{'O1 (ir/x86/mem/call)':<21} | "
        f"{'O2 (ir/x86/mem/call)':<21} | "
        f"{'O3 (ir/x86/mem/call)':<21} | "
        f"{'BASE-O1':<8} | {'TARGET-O2/O3'}"
    )
    print(hdr)
    print("-" * 116)

    def _fmt_m(cm: Optional[CombinedMetrics]) -> str:
        if cm is None:
            return "ERR"
        ir_s = str(cm.ir_ops) if has_ir else "-"
        return f"{ir_s:>3}/{cm.x86_insns:>3}/{cm.mem_ops:>2}/{cm.calls:>2}"

    agg = {lvl: CombinedMetrics() for lvl in ("O0", "O1", "O2", "O3")}
    base_files_ok = 0
    base_files_fail = 0
    target_dir_pass = 0
    target_dir_tot = 0
    target_files_active = 0
    target_files_pending = 0

    for rep in reports:
        label = f"{','.join(rep.passes)} ({Path(rep.rel_path).stem})"
        if len(label) > 28:
            label = label[:25] + "..."
        m0 = rep.metrics_by_level.get("O0")
        m1 = rep.metrics_by_level.get("O1")
        m2 = rep.metrics_by_level.get("O2")
        m3 = rep.metrics_by_level.get("O3")

        for lvl, m in (("O0", m0), ("O1", m1), ("O2", m2), ("O3", m3)):
            if m is not None:
                a = agg[lvl]
                a.ir_ops += m.ir_ops
                a.x86_insns += m.x86_insns
                a.mem_ops += m.mem_ops
                a.calls += m.calls
                a.stack_bytes += m.stack_bytes
                a.text_bytes += m.text_bytes

        if rep.compile_error or rep.baseline_status == "FAIL":
            base_files_fail += 1
        elif rep.baseline_status == "PASS":
            base_files_ok += 1

        t_pass = rep.target_o2_passed + rep.target_o3_passed
        t_tot = rep.target_o2_total + rep.target_o3_total
        target_dir_pass += t_pass
        target_dir_tot += t_tot

        t_parts: List[str] = []
        if rep.target_o2_total > 0:
            t_parts.append(f"O2:{rep.target_o2_status}({rep.target_o2_passed}/{rep.target_o2_total})")
        if rep.target_o3_total > 0:
            t_parts.append(f"O3:{rep.target_o3_status}({rep.target_o3_passed}/{rep.target_o3_total})")
        t_summary = " ".join(t_parts) if t_parts else "N/A"

        if t_tot > 0:
            if t_pass == t_tot:
                target_files_active += 1
            else:
                target_files_pending += 1

        b_str = rep.baseline_status
        if rep.baseline_total > 0:
            b_str = f"{rep.baseline_status}({rep.baseline_passed}/{rep.baseline_total})"

        print(
            f"{label:<28} | "
            f"{_fmt_m(m0):<21} | "
            f"{_fmt_m(m1):<21} | "
            f"{_fmt_m(m2):<21} | "
            f"{_fmt_m(m3):<21} | "
            f"{b_str:<8} | {t_summary}"
        )

        if rep.compile_error:
            print(f"    [COMPILE_ERROR] {rep.rel_path}: {rep.compile_error}")
        for dr in rep.directive_results:
            if dr.tier == "BASELINE" and dr.status == "FAIL":
                print(
                    f"    [BASELINE-FAIL] {rep.rel_path}:{dr.lineno} "
                    f"OPT-{dr.tier}-{dr.level}-{dr.kind}: {dr.expr} -> {dr.detail}"
                )
            elif dr.tier == "TARGET" and dr.status == "FAIL" and (strict_target or verbose):
                tag = "TARGET-FAIL" if strict_target else "TARGET-PENDING"
                print(
                    f"    [{tag}] {rep.rel_path}:{dr.lineno} "
                    f"OPT-{dr.tier}-{dr.level}-{dr.kind}: {dr.expr} -> {dr.detail}"
                )

    print("-" * 116)
    print(
        f"{'AGGREGATE TOTALS':<28} | "
        f"{_fmt_m(agg['O0']):<21} | "
        f"{_fmt_m(agg['O1']):<21} | "
        f"{_fmt_m(agg['O2']):<21} | "
        f"{_fmt_m(agg['O3']):<21} | "
        f"FAIL={base_files_fail:<3} | "
        f"ACTIVE={target_files_active} PENDING={target_files_pending} ({target_dir_pass}/{target_dir_tot} dirs)"
    )

    o0_x86 = max(1, agg["O0"].x86_insns)
    o2_x86_delta = 100.0 * (agg["O2"].x86_insns - agg["O0"].x86_insns) / o0_x86
    o3_x86_delta = 100.0 * (agg["O3"].x86_insns - agg["O0"].x86_insns) / o0_x86
    extra_ir_note = ""
    if has_ir and agg["O0"].ir_ops > 0:
        o2_ir_delta = 100.0 * (agg["O2"].ir_ops - agg["O0"].ir_ops) / agg["O0"].ir_ops
        o3_ir_delta = 100.0 * (agg["O3"].ir_ops - agg["O0"].ir_ops) / agg["O0"].ir_ops
        extra_ir_note = f" | live_ir delta vs O0: O2={o2_ir_delta:+.1f}%, O3={o3_ir_delta:+.1f}%"
    print(
        f"Code-Quality Delta vs -O0: x86_insns O2={o2_x86_delta:+.1f}%, O3={o3_x86_delta:+.1f}% | "
        f"text_bytes O0={agg['O0'].text_bytes}B -> O2={agg['O2'].text_bytes}B -> O3={agg['O3'].text_bytes}B"
        f"{extra_ir_note}"
    )

    transforms_ok = (base_files_fail == 0) and (not strict_target or target_files_pending == 0)
    scorecard_json = {
        "strict_target_transforms": strict_target,
        "passed": transforms_ok,
        "baseline_files_passed": base_files_ok,
        "baseline_files_failed": base_files_fail,
        "target_files_active": target_files_active,
        "target_files_pending": target_files_pending,
        "target_directives_active": target_dir_pass,
        "target_directives_total": target_dir_tot,
        "aggregate_metrics": {
            lvl: {
                "ir_ops": agg[lvl].ir_ops,
                "x86_insns": agg[lvl].x86_insns,
                "mem_ops": agg[lvl].mem_ops,
                "calls": agg[lvl].calls,
                "stack_bytes": agg[lvl].stack_bytes,
                "text_bytes": agg[lvl].text_bytes,
            }
            for lvl in ("O0", "O1", "O2", "O3")
        },
        "files": [
            {
                "rel_path": r.rel_path,
                "passes": r.passes,
                "analyzed_funcs": r.analyzed_funcs,
                "baseline_status": r.baseline_status,
                "baseline_passed": r.baseline_passed,
                "baseline_total": r.baseline_total,
                "target_o2_status": r.target_o2_status,
                "target_o2_passed": r.target_o2_passed,
                "target_o2_total": r.target_o2_total,
                "target_o3_status": r.target_o3_status,
                "target_o3_passed": r.target_o3_passed,
                "target_o3_total": r.target_o3_total,
                "compile_error": r.compile_error,
                "metrics": {
                    lvl: {
                        "ir_ops": cm.ir_ops,
                        "x86_insns": cm.x86_insns,
                        "mem_ops": cm.mem_ops,
                        "calls": cm.calls,
                        "idiv": cm.idiv,
                        "imul": cm.imul,
                        "push": cm.push,
                        "pop": cm.pop,
                        "stack_bytes": cm.stack_bytes,
                        "text_bytes": cm.text_bytes,
                    }
                    for lvl, cm in r.metrics_by_level.items()
                },
                "directives": [
                    {
                        "tier": d.tier,
                        "level": d.level,
                        "kind": d.kind,
                        "expr": d.expr,
                        "lineno": d.lineno,
                        "status": d.status,
                        "detail": d.detail,
                    }
                    for d in r.directive_results
                ],
            }
            for r in reports
        ],
    }
    return transforms_ok, scorecard_json


# ---------------------------------------------------------------------------
# CLI Entry Point
# ---------------------------------------------------------------------------

def build_arg_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        description="Master Multi-Optimization Differential Equivalence & White-Box Transform Runner for gpucc."
    )
    ap.add_argument(
        "--compiler",
        choices=["gpucc-client", "gpucc", "gcc", "clang"],
        default="gpucc-client",
        help="Compiler under test (default: gpucc-client)",
    )
    ap.add_argument("--compiler-bin", default=None, help="Override path to target compiler binary")
    ap.add_argument(
        "--opt-levels",
        default="O0,O1,O2,O3,Os",
        help="Comma-separated optimization levels (default: O0,O1,O2,O3,Os; accepts O0/-O0, Ofast, Og)",
    )
    ap.add_argument(
        "--category",
        action="append",
        default=[],
        help="Filter tests/opt/<category>/ (comma-separated or repeatable; default: all)",
    )
    ap.add_argument(
        "--tests-dir",
        default=str(DEFAULT_OPT_TESTS_DIR),
        help="Path to optimization test directory (default: tests/opt)",
    )
    ap.add_argument(
        "--also-suites",
        default="",
        help="Optional comma-separated extra suites to run across --opt-levels (c11-c23, c-testsuite, gcc-torture, existing, preprocessor)",
    )
    ap.add_argument(
        "--torture-limit",
        type=int,
        default=100,
        help="Sample size limit when gcc-torture is included in --also-suites (default: 100; 0=all)",
    )
    ap.add_argument(
        "--golden",
        choices=["none", "gcc", "clang", "clang-ubsan"],
        default="gcc",
        help="Golden reference compiler for differential exit-code & stdout verification (default: gcc)",
    )
    ap.add_argument(
        "--mixed-opt",
        action="store_true",
        help="On multi-TU tests (// EXTRA_SOURCES:), also compile & link main@-O0+extras@-O3 and main@-O3+extras@-O0",
    )
    ap.add_argument(
        "--batch-check",
        action="store_true",
        help="Compile single-file tests in multi-TU --outdir batch waves at -O2/-O3 and verify equivalence vs -O0",
    )
    ap.add_argument(
        "--check-transforms",
        action="store_true",
        help="Run white-box IR & objdump -d transformation & metric analyzer on tests/opt/transforms/*.c",
    )
    ap.add_argument(
        "--strict-target-transforms",
        action="store_true",
        help="With --check-transforms, fail exit code if OPT-TARGET-O2/O3-* directives are still PENDING",
    )
    ap.add_argument(
        "--verify",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="Enable/disable --verify (--verify-ir + --verify-elf + brace check) for gpucc (default: enabled)",
    )
    ap.add_argument("--std", default=None, help="Optional C standard override (e.g. c99, c11, c17, c23)")
    ap.add_argument("--filter", default=None, help="Regex filter on test ID")
    ap.add_argument("--limit", type=int, default=None, help="Optional max test count limit")
    ap.add_argument(
        "--jobs",
        "-j",
        type=int,
        default=None,
        help="Parallel worker count (default: 8 for gpucc-client, 4 for gpucc, 16 for gcc/clang)",
    )
    ap.add_argument(
        "--daemons",
        type=int,
        default=1,
        help="Max concurrent GPU daemons / GPU processes (default: 1, VRAM-safe)",
    )
    ap.add_argument("--timeout", type=float, default=20.0, help="Per-step timeout in seconds (default: 20.0)")
    ap.add_argument("--daemon-sock", default=None, help="Custom private Unix socket path for gpucc-client")
    ap.add_argument("--json-out", default=None, help="Write structured JSON report to path")
    ap.add_argument("--verbose", "-v", action="store_true", help="Print verbose per-test and directive details")
    return ap


def _coalesce_hyphen_args(raw_argv: Sequence[str]) -> List[str]:
    """Allow space-separated leading-hyphen values like `--opt-levels -O0,-O2` or `--std -std=c23`."""
    flag_set = {"--opt-levels", "--std"}
    out: List[str] = []
    i = 0
    n = len(raw_argv)
    while i < n:
        tok = raw_argv[i]
        if tok in flag_set and i + 1 < n and (
            raw_argv[i + 1].startswith("-O") or raw_argv[i + 1].startswith("-std=")
        ):
            out.append(f"{tok}={raw_argv[i + 1]}")
            i += 2
            continue
        out.append(tok)
        i += 1
    return out


def main(argv: Optional[Sequence[str]] = None) -> int:
    eff_argv = _coalesce_hyphen_args(sys.argv[1:] if argv is None else argv)
    args = build_arg_parser().parse_args(eff_argv)

    try:
        opt_levels = parse_opt_levels_csv(args.opt_levels)
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    compiler_bin = args.compiler_bin or default_compiler_bin(args.compiler)
    if "/" in compiler_bin:
        if not os.path.isfile(compiler_bin) or not os.access(compiler_bin, os.X_OK):
            print(f"ERROR: compiler binary not found or not executable: {compiler_bin}", file=sys.stderr)
            return 2
    else:
        if shutil.which(compiler_bin) is None:
            print(f"ERROR: compiler binary not found in PATH: {compiler_bin}", file=sys.stderr)
            return 2

    if args.jobs is not None:
        jobs = max(1, args.jobs)
    elif args.compiler == "gpucc-client":
        jobs = 8
    elif args.compiler == "gpucc":
        jobs = 4
    else:
        jobs = 16

    cli_std_flag = normalize_std_flag(args.std)

    cat_tokens: List[str] = []
    for raw_c in args.category:
        cat_tokens.extend(x.strip() for x in raw_c.split(",") if x.strip())
    cat_filter: Optional[Set[str]] = None
    if cat_tokens and "all" not in cat_tokens:
        cat_filter = set(cat_tokens)

    tests_dir = Path(args.tests_dir)
    opt_cases, discovered_transforms = discover_opt_tests(tests_dir, categories=cat_filter)

    # Also explicitly scan tests_dir/transforms/*.c when --check-transforms is set (even if --category filtered execution tests)
    transform_paths: List[Path] = list(discovered_transforms)
    if args.check_transforms and tests_dir.is_dir():
        xform_subdir = tests_dir / "transforms"
        scan_root = xform_subdir if xform_subdir.is_dir() else tests_dir
        seen_xp = {p.resolve() for p in transform_paths}
        for sp in sorted(scan_root.rglob("*.c")):
            if sp.resolve() in seen_xp:
                continue
            if "helpers" in sp.relative_to(scan_root).parts or sp.name.endswith("_helper.c"):
                continue
            _, _, _, _, has_xf = parse_c_file_metadata(sp)
            if has_xf or scan_root == xform_subdir:
                transform_paths.append(sp)
                seen_xp.add(sp.resolve())

    all_cases: List[OptTestCase] = list(opt_cases)
    if args.also_suites.strip():
        for sname in [x.strip() for x in args.also_suites.split(",") if x.strip()]:
            try:
                all_cases.extend(discover_extra_suite(sname, torture_limit=args.torture_limit))
            except ValueError as exc:
                print(f"ERROR: {exc}", file=sys.stderr)
                return 2

    if args.filter:
        fre = re.compile(args.filter)
        all_cases = [c for c in all_cases if fre.search(c.test_id)]
        transform_paths = [p for p in transform_paths if fre.search(p.as_posix())]

    if args.limit is not None:
        all_cases = all_cases[: args.limit]

    if not all_cases and not (args.check_transforms and transform_paths):
        print(
            f"ERROR: no tests discovered (tests_dir={tests_dir}, also_suites={args.also_suites!r}).",
            file=sys.stderr,
        )
        return 2

    daemon_pool = DaemonPool(
        compiler=args.compiler,
        compiler_bin=compiler_bin,
        jobs=jobs,
        num_daemons=args.daemons,
        explicit_sock=args.daemon_sock,
    )

    t_start = time.monotonic()
    case_results: List[OptCaseResult] = []
    batch_pass = 0
    batch_total = 0
    batch_failures: List[BatchWaveFailure] = []
    transform_reports: List[TransformFileReport] = []

    try:
        daemon_pool.prewarm(timeout_s=args.timeout)

        # 1. Run Multi-Opt Matrix (+ --mixed-opt on multi-TU tests)
        if all_cases:
            def _worker(tc: OptTestCase) -> OptCaseResult:
                return execute_opt_matrix_case(
                    tc=tc,
                    compiler=args.compiler,
                    compiler_bin=compiler_bin,
                    opt_levels=opt_levels,
                    golden_mode=args.golden,
                    mixed_opt=args.mixed_opt,
                    verify=args.verify,
                    timeout_s=args.timeout,
                    daemon_pool=daemon_pool,
                    cli_std_flag=cli_std_flag,
                )

            with concurrent.futures.ThreadPoolExecutor(max_workers=min(jobs, len(all_cases))) as ex:
                case_results = list(ex.map(_worker, all_cases))

        # 2. Run Multi-TU Batch Wave Check (--batch-check)
        if args.batch_check and all_cases:
            res_by_id = {r.test_id: r for r in case_results}
            batch_pass, batch_total, batch_failures = run_batch_wave_check(
                cases=all_cases,
                case_results=res_by_id,
                compiler=args.compiler,
                compiler_bin=compiler_bin,
                opt_levels=opt_levels,
                verify=args.verify,
                timeout_s=args.timeout,
                daemon_pool=daemon_pool,
                cli_std_flag=cli_std_flag,
            )

        # 3. Run White-Box IR & Disassembly Transformation Analyzer (--check-transforms)
        if args.check_transforms and transform_paths:
            specs = [parse_transform_spec(p, tests_dir) for p in transform_paths]

            def _xform_worker(sp: TransformSpec) -> TransformFileReport:
                return analyze_transform_file(
                    spec=sp,
                    compiler=args.compiler,
                    compiler_bin=compiler_bin,
                    verify=args.verify,
                    timeout_s=args.timeout,
                    daemon_pool=daemon_pool,
                    cli_std_flag=cli_std_flag,
                )

            with concurrent.futures.ThreadPoolExecutor(max_workers=min(jobs, len(specs))) as ex:
                transform_reports = list(ex.map(_xform_worker, specs))
    finally:
        daemon_pool.shutdown_all()

    wall_s = time.monotonic() - t_start

    # ------------------------------------------------------------------
    # Reporting
    # ------------------------------------------------------------------
    opt_csv_disp = ",".join(opt_levels)
    print(
        f"=== gpucc Multi-Opt Matrix Runner ({args.compiler}: {compiler_bin}) ===\n"
        f"Opt Levels: [{opt_csv_disp}] | Golden: {args.golden} | Verify: {args.verify} | "
        f"Mixed-Opt: {args.mixed_opt} | Batch-Check: {args.batch_check} | Jobs: {jobs}"
    )

    per_opt_counts: Dict[str, Counter] = {fl: Counter() for fl in opt_levels}
    mixed_counts: Counter = Counter()
    by_group: Dict[str, List[OptCaseResult]] = defaultdict(list)

    for r in case_results:
        grp_key = f"{r.suite}/{r.category}" if r.suite != r.category else r.suite
        by_group[grp_key].append(r)
        for fl in opt_levels:
            st = r.per_opt.get(fl, "SKIP")
            per_opt_counts[fl]["PASS" if st == "PASS" else "FAIL"] += 1
        for mtag, mst in r.mixed_opt.items():
            mixed_counts["PASS" if mst == "PASS" else "FAIL"] += 1

    if case_results:
        for grp in sorted(by_group):
            items = by_group[grp]
            gp = sum(1 for x in items if x.passed)
            print(f"  [{grp:<22}] {gp}/{len(items)} passed across all {len(opt_levels)} opt levels")
            for r in items:
                if not r.passed or args.verbose:
                    opt_summary = " ".join(f"{opt_label(k)}={v}" for k, v in r.per_opt.items())
                    mix_s = (
                        " | mixed: " + " ".join(f"{k}={v}" for k, v in r.mixed_opt.items())
                        if r.mixed_opt
                        else ""
                    )
                    reason_s = f" -- {r.reason}" if r.reason else ""
                    print(f"    {r.status:<7} {r.test_id} ({r.elapsed_s*1000:.0f}ms) [{opt_summary}{mix_s}]{reason_s}")

        print("\nPer-Opt-Level Breakdown:")
        for fl in opt_levels:
            c = per_opt_counts[fl]
            tot_fl = c["PASS"] + c["FAIL"]
            print(f"  {fl:<7}: PASS={c['PASS']}/{tot_fl}  FAIL={c['FAIL']}")

        if args.mixed_opt:
            mtot = mixed_counts["PASS"] + mixed_counts["FAIL"]
            print(f"  MIXED  : PASS={mixed_counts['PASS']}/{mtot}  FAIL={mixed_counts['FAIL']} (O0<->O3 multi-TU links)")

    if args.batch_check:
        print(
            f"\nMulti-TU Batch Wave Check (--outdir -c): "
            f"PASS={batch_pass}/{batch_total}  FAIL={len(batch_failures)}"
        )
        for bf in batch_failures[: (len(batch_failures) if args.verbose else 20)]:
            print(f"  [BATCH_FAIL] {bf.test_id} @ {bf.opt_flag}: {bf.reason}")

    transforms_ok = True
    scorecard_json: Optional[Dict[str, Any]] = None
    if args.check_transforms:
        if transform_reports:
            transforms_ok, scorecard_json = print_transform_scorecard(
                transform_reports,
                compiler=args.compiler,
                strict_target=args.strict_target_transforms,
                verbose=args.verbose,
            )
        else:
            print("\n[check-transforms] No transform-annotated .c files discovered.")

    matrix_pass = sum(1 for r in case_results if r.passed)
    matrix_fail = len(case_results) - matrix_pass
    overall_ok = (matrix_fail == 0) and (len(batch_failures) == 0) and transforms_ok

    print(
        f"\nSUMMARY: matrix={matrix_pass}/{len(case_results)} passed ({matrix_fail} failed) | "
        f"batch_failures={len(batch_failures)} | transforms_ok={transforms_ok} | wall={wall_s:.2f}s"
    )

    if args.json_out:
        out_p = Path(args.json_out)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "compiler": args.compiler,
            "compiler_bin": compiler_bin,
            "opt_levels": opt_levels,
            "golden": args.golden,
            "verify": args.verify,
            "mixed_opt": args.mixed_opt,
            "batch_check": args.batch_check,
            "check_transforms": args.check_transforms,
            "strict_target_transforms": args.strict_target_transforms,
            "overall_passed": overall_ok,
            "wall_seconds": round(wall_s, 3),
            "matrix": {
                "total": len(case_results),
                "passed": matrix_pass,
                "failed": matrix_fail,
                "per_opt_counts": {fl: dict(per_opt_counts[fl]) for fl in opt_levels},
                "mixed_opt_counts": dict(mixed_counts),
                "failures": [
                    {
                        "test_id": r.test_id,
                        "suite": r.suite,
                        "category": r.category,
                        "status": r.status,
                        "failure_category": r.failure_category,
                        "reason": r.reason,
                        "per_opt": r.per_opt,
                        "mixed_opt": r.mixed_opt,
                    }
                    for r in case_results
                    if not r.passed
                ],
            },
            "batch_wave": {
                "enabled": args.batch_check,
                "passed": batch_pass,
                "total": batch_total,
                "failures": [
                    {"test_id": bf.test_id, "opt_flag": bf.opt_flag, "reason": bf.reason}
                    for bf in batch_failures
                ],
            },
            "transforms": scorecard_json,
        }
        out_p.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")

    return 0 if overall_ok else 1


if __name__ == "__main__":
    sys.exit(main())
