#!/usr/bin/env python3
"""
Phase 2 System V AMD64 Cross-ABI Differential Fuzzer & Curated Static ABI Suite.

Generates deterministic C99 cross-translation-unit ABI test triplets
(abi_common.h, caller.c, callee.c) covering:
  1. Small structs (1..16B): INTEGER, SSE, and mixed INTEGER+SSE eightbytes (pass & return by value)
  2. Large structs (17..64B, MEMORY class): hidden sret pointer in RDI shifting GP regs
  3. Signed/unsigned bitfields (1..31 bits, :0 force alignment, byte/word straddling)
  4. Deep parameter lists spilling >6 GP regs AND >8 XMM regs simultaneously, plus
     16B struct-at-register-boundary partial-fit spill rules (5 GP / 7 XMM boundary)
  5. Variadic functions (va_list/va_start/va_arg/va_copy/va_end) spilling both GP & FP reg save areas
  6. Function pointer callbacks invoked back across the ABI boundary

Tests BIDIRECTIONALLY:
  Dir A (ref -> target): ref compiles caller.c, target compiles callee.c
  Dir B (target -> ref): target compiles caller.c, ref compiles callee.c
"""

import argparse
import concurrent.futures
import json
import os
import queue
import random
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

ROOT = Path(__file__).resolve().parent.parent
STATIC_ABI_DIR = ROOT / "tests" / "abi"
FLAGS_RE = re.compile(r"^\s*//\s*FLAGS:\s*(.+?)\s*$")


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


_GCC_LT14_CACHE: Dict[str, bool] = {}
_GCC_LT14_LOCK = threading.Lock()


def is_gcc_lt_14(gcc_bin: str = "gcc") -> bool:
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


def translate_abi_flags(flags: Sequence[str], compiler: str, compiler_bin: str) -> List[str]:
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


def parse_triplet_flags(src_dir: str) -> List[str]:
    """Parse optional // FLAGS: directives from abi_common.h or caller.c in src_dir."""
    flags: List[str] = []
    for fname in ("abi_common.h", "caller.c"):
        fpath = os.path.join(src_dir, fname)
        if not os.path.isfile(fpath):
            continue
        with open(fpath, "r", encoding="utf-8", errors="replace") as f:
            for idx, line in enumerate(f):
                if idx >= 15:
                    break
                m = FLAGS_RE.match(line)
                if m:
                    for tok in shlex.split(m.group(1)):
                        if tok not in flags:
                            flags.append(tok)
        if flags:
            break
    return flags


class CompilerDriver:
    def __init__(
        self,
        compiler: str,
        compiler_bin: Optional[str],
        daemon_sock: Optional[str],
        verify: bool,
        compile_timeout: float,
        daemons: int = 1,
        default_std: str = "c99",
    ):
        self.compiler = compiler
        self.compiler_bin = compiler_bin or default_compiler_bin(compiler)
        self.daemon_sock = daemon_sock
        self.daemons = max(1, min(2, int(daemons)))
        self.verify = verify
        self.compile_timeout = compile_timeout
        self.default_std = default_std
        self.supports_timeout_flag = False
        self.timeout_flag_equals = False

        self._lock = threading.Lock()
        self._worker_socks: Dict[int, str] = {}
        self._slot_locks: Dict[int, threading.Lock] = {
            slot: threading.Lock() for slot in range(self.daemons)
        }
        self._spawned_socks: List[str] = []

        if self.compiler in ("gpucc", "gpucc-client") and os.path.exists(self.compiler_bin):
            self._probe_flags()

    def _probe_flags(self) -> None:
        probe_bin = self.compiler_bin
        if self.compiler == "gpucc-client":
            sib = os.path.join(os.path.dirname(self.compiler_bin), "gpucc")
            if os.path.exists(sib):
                probe_bin = sib
        _, out, err, _, _ = run_cmd([probe_bin, "--help"], timeout=5)
        h = out + "\n" + err
        if "--timeout-ms=" in h:
            self.supports_timeout_flag = True
            self.timeout_flag_equals = True
        elif "--timeout-ms" in h:
            self.supports_timeout_flag = True
            self.timeout_flag_equals = False

    def get_sock(self, worker_id: int) -> Optional[str]:
        if self.compiler != "gpucc-client":
            return None
        if self.daemon_sock:
            return self.daemon_sock
        slot = worker_id % self.daemons
        with self._lock:
            if slot not in self._worker_socks:
                s = f"/tmp/gpucc_phase2_abi_sock_{os.getpid()}_{slot}.sock"
                self._worker_socks[slot] = s
                self._spawned_socks.append(s)
            return self._worker_socks[slot]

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
                    self.compile_obj(warm_c, warm_o, warm_dir, worker_id=slot)
            finally:
                self.compile_timeout = orig_to
        finally:
            shutil.rmtree(warm_dir, ignore_errors=True)

    def compile_obj(
        self,
        src_c: str,
        out_o: str,
        inc_dir: str,
        worker_id: int = 0,
        extra_flags: Optional[Sequence[str]] = None,
    ) -> Tuple[int, str, str, bool, float, List[str]]:
        env = os.environ.copy()
        raw_flags = list(extra_flags) if extra_flags else []
        if not any(f.startswith("-std=") for f in raw_flags):
            raw_flags = [f"-std={self.default_std}"] + raw_flags
        eff_flags = translate_abi_flags(raw_flags, self.compiler, self.compiler_bin)

        if self.compiler in ("gcc", "clang"):
            cc_opt = [] if any(f.startswith("-O") for f in eff_flags) else ["-O2"]
            cmd = [self.compiler_bin, *eff_flags, *cc_opt, "-w", f"-I{inc_dir}", "-c", src_c, "-o", out_o]
        else:
            timeout_ms = max(1000, int(self.compile_timeout * 1000))
            env["GPUCC_TIMEOUT_MS"] = str(timeout_ms)
            cmd = [self.compiler_bin]
            if self.compiler == "gpucc-client":
                sock = self.get_sock(worker_id)
                if sock:
                    cmd += ["--daemon-sock", sock]
            if self.verify:
                cmd.append("--verify")
            if self.supports_timeout_flag:
                if self.timeout_flag_equals:
                    cmd.append(f"--timeout-ms={timeout_ms}")
                else:
                    cmd += ["--timeout-ms", str(timeout_ms)]
            cmd += [*eff_flags, "-c", f"-I{inc_dir}", src_c, "-o", out_o]
        if self.compiler in ("gpucc", "gpucc-client"):
            slot = 0 if self.daemon_sock else (worker_id % self.daemons)
            with self._slot_locks[slot]:
                rc, out, err, to, dt = run_cmd(cmd, timeout=self.compile_timeout + 3.0, env=env)
            if rc == 124:
                to = True
        else:
            rc, out, err, to, dt = run_cmd(cmd, timeout=self.compile_timeout, env=env)
        return rc, out, err, to, dt, cmd

    def cleanup(self) -> None:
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


# ---------------------------------------------------------------------------
# Deterministic C99 System V AMD64 ABI Test Generator
# ---------------------------------------------------------------------------

SCALAR_TYPES = [
    ("int8_t", "i8"),
    ("uint8_t", "u8"),
    ("int16_t", "i16"),
    ("uint16_t", "u16"),
    ("int32_t", "i32"),
    ("uint32_t", "u32"),
    ("int64_t", "i64"),
    ("uint64_t", "u64"),
    ("_Bool", "b"),
    ("float", "f32"),
    ("double", "f64"),
]

# Predefined interesting System V AMD64 struct templates spanning all ABI classes
SMALL_INT_TEMPLATES = [
    ("int_1b", [("uint8_t", "a")]),
    ("int_3b", [("int8_t", "a"), ("uint8_t", "b"), ("int8_t", "c")]),
    ("int_6b", [("int16_t", "a"), ("int8_t", "b"), ("uint16_t", "c")]),
    ("int_8b", [("int32_t", "a"), ("int16_t", "b"), ("uint8_t", "c"), ("_Bool", "d")]),
    ("int_12b", [("int32_t", "a"), ("int32_t", "b"), ("int16_t", "c"), ("int8_t", "d")]),
    ("int_16b_2q", [("int64_t", "a"), ("uint64_t", "b")]),
    ("int_16b_mix", [("int8_t", "a"), ("int32_t", "b"), ("int16_t", "c"), ("int64_t", "d")]),
]

SMALL_SSE_TEMPLATES = [
    ("sse_1f", [("float", "a")]),
    ("sse_2f", [("float", "a"), ("float", "b")]),
    ("sse_3f", [("float", "a"), ("float", "b"), ("float", "c")]),
    ("sse_4f", [("float", "a"), ("float", "b"), ("float", "c"), ("float", "d")]),
    ("sse_1d", [("double", "a")]),
    ("sse_2d", [("double", "a"), ("double", "b")]),
    ("sse_2f_1d", [("float", "a"), ("float", "b"), ("double", "c")]),
    ("sse_1d_1f", [("double", "a"), ("float", "b")]),
]

SMALL_MIXED_TEMPLATES = [
    # EB0: int+float -> INTEGER; EB1: double -> SSE
    ("mix_if_d", [("int32_t", "i"), ("float", "f"), ("double", "d")]),
    # EB0: double -> SSE; EB1: char+short -> INTEGER
    ("mix_d_cs", [("double", "d"), ("int8_t", "c"), ("int16_t", "s")]),
    # EB0: float+float -> SSE; EB1: int64 -> INTEGER
    ("mix_ff_q", [("float", "a"), ("float", "b"), ("int64_t", "q")]),
    # EB0: float+int -> INTEGER; EB1: float+float -> SSE
    ("mix_fi_ff", [("float", "a"), ("int32_t", "i"), ("float", "b"), ("float", "c")]),
    # EB0: int16+int16+float -> INTEGER; EB1: float -> SSE
    ("mix_ssf_f", [("int16_t", "x"), ("uint16_t", "y"), ("float", "z"), ("float", "w")]),
    # EB0: double -> SSE; EB1: int32+float -> INTEGER
    ("mix_d_if", [("double", "d"), ("int32_t", "i"), ("float", "f")]),
    # EB0: uint8+float -> INTEGER; EB1: double -> SSE
    ("mix_bf_d", [("uint8_t", "b"), ("float", "f"), ("double", "d")]),
]

LARGE_STRUCT_TEMPLATES = [
    # 17..24 bytes (MEMORY class, triggers hidden sret pointer in RDI)
    ("mem_17b", [("uint64_t", "a"), ("uint64_t", "b"), ("uint8_t", "c")]),
    ("mem_20b_f", [("float", "a"), ("float", "b"), ("float", "c"), ("float", "d"), ("float", "e")]),
    ("mem_24b_d", [("double", "a"), ("double", "b"), ("double", "c")]),
    ("mem_24b_mix", [("int64_t", "a"), ("double", "b"), ("int32_t", "c"), ("float", "d")]),
    # 32..48 bytes
    ("mem_32b", [("int64_t", "a"), ("double", "b"), ("uint32_t", "c"), ("float", "d"), ("int16_t", "e"), ("int64_t", "f")]),
    ("mem_40b", [("double", "a"), ("int64_t", "b"), ("double", "c"), ("uint64_t", "d"), ("int32_t", "e"), ("float", "f")]),
    # 56..64 bytes
    ("mem_56b", [("int64_t", "a"), ("double", "b"), ("int64_t", "c"), ("double", "d"), ("uint32_t", "e"), ("float", "f"), ("int64_t", "g"), ("uint64_t", "h")]),
    ("mem_64b", [("uint64_t", "a"), ("double", "b"), ("int64_t", "c"), ("double", "d"), ("uint64_t", "e"), ("double", "f"), ("int32_t", "g"), ("float", "h"), ("int64_t", "k")]),
]

BITFIELD_TEMPLATES = [
    # Small (<= 8B) straddling byte boundaries
    ("bf_small_straddle", [
        ("unsigned int", "a", 5),
        ("signed int", "b", 7),
        ("unsigned int", "c", 9),
        ("signed int", "d", 11),
    ]),
    # Small (<= 16B) with :0 force-alignment and mixed scalar
    ("bf_zero_align", [
        ("unsigned int", "a", 6),
        ("signed int", "b", 5),
        ("unsigned int", "", 0),
        ("signed int", "c", 13),
        ("unsigned int", "d", 19),
        ("int16_t", "tail", None),
    ]),
    # Small (<= 16B) straddling 32-bit storage unit boundary + float in EB1 (INTEGER+SSE mixed!)
    ("bf_mixed_sse", [
        ("unsigned int", "a", 11),
        ("signed int", "b", 13),
        ("unsigned int", "c", 15),
        ("double", "d", None),
    ]),
    # Wide bitfields up to 31 bits + 1-bit signed/unsigned
    ("bf_wide_31", [
        ("unsigned int", "flag", 1),
        ("signed int", "s1", 1),
        ("unsigned int", "u31", 31),
        ("signed int", "s31", 31),
        ("unsigned int", "u17", 17),
    ]),
    # Large (> 16B) bitfield struct (MEMORY class)
    ("bf_large_mem", [
        ("unsigned int", "a", 7),
        ("signed int", "b", 10),
        ("unsigned int", "c", 12),
        ("unsigned int", "", 0),
        ("signed int", "d", 25),
        ("unsigned int", "e", 29),
        ("double", "x", None),
        ("int64_t", "y", None),
    ]),
]


def rand_val(rng: random.Random, ctype: str, width: Optional[int] = None) -> Any:
    """Return a deterministic, strictly in-range, UB-free C value for ctype / bitfield width."""
    if width is not None:
        if "unsigned" in ctype:
            if width == 1:
                return rng.choice([0, 1])
            hi = (1 << width) - 1
            return rng.choice([0, 1, hi, hi // 2, rng.randint(0, hi)])
        else:
            if width == 1:
                return rng.choice([-1, 0])
            lo = -(1 << (width - 1))
            hi = (1 << (width - 1)) - 1
            return rng.choice([lo, -1, 0, 1, hi, rng.randint(lo, hi)])

    if ctype == "_Bool":
        return rng.choice([0, 1])
    if ctype == "int8_t":
        return rng.randint(-120, 120)
    if ctype == "uint8_t":
        return rng.randint(0, 250)
    if ctype == "int16_t":
        return rng.randint(-30000, 30000)
    if ctype == "uint16_t":
        return rng.randint(0, 65000)
    if ctype == "int32_t":
        return rng.randint(-1000000000, 1000000000)
    if ctype == "uint32_t":
        return rng.randint(0, 4000000000)
    if ctype == "int64_t":
        return rng.randint(-(1 << 58), (1 << 58))
    if ctype == "uint64_t":
        return rng.randint(0, (1 << 60))
    if ctype == "float":
        # Exact dyadic rational (multiples of 1/16) -> zero float rounding ambiguity
        return rng.randint(-4096, 4096) / 16.0
    if ctype == "double":
        # Exact dyadic rational (multiples of 1/64) -> zero double rounding ambiguity
        return rng.randint(-65536, 65536) / 64.0
    raise ValueError(f"Unsupported type: {ctype}")


def c_lit(ctype: str, val: Any, width: Optional[int] = None) -> str:
    if width is not None:
        if "unsigned" in ctype:
            return f"{int(val)}U"
        return f"({int(val)})"
    if ctype == "_Bool":
        return "(_Bool)1" if val else "(_Bool)0"
    if ctype == "int8_t":
        return f"(int8_t)({int(val)})"
    if ctype == "uint8_t":
        return f"(uint8_t)({int(val)}U)"
    if ctype == "int16_t":
        return f"(int16_t)({int(val)})"
    if ctype == "uint16_t":
        return f"(uint16_t)({int(val)}U)"
    if ctype == "int32_t":
        return f"(int32_t)({int(val)})"
    if ctype == "uint32_t":
        return f"(uint32_t)({int(val)}U)"
    if ctype == "int64_t":
        return f"(int64_t)({int(val)}LL)"
    if ctype == "uint64_t":
        return f"(uint64_t)({int(val)}ULL)"
    if ctype == "float":
        return f"{val:.6f}f"
    if ctype == "double":
        return f"{val:.8f}"
    return str(val)


def fmt_spec_and_cast(ctype: str, expr: str, width: Optional[int] = None) -> Tuple[str, str]:
    if width is not None:
        if "unsigned" in ctype:
            return "%u", f"(unsigned int)({expr})"
        return "%d", f"(int)({expr})"
    if ctype in ("int8_t", "int16_t", "int32_t", "_Bool"):
        return "%d", f"(int)({expr})"
    if ctype in ("uint8_t", "uint16_t", "uint32_t"):
        return "%u", f"(unsigned int)({expr})"
    if ctype == "int64_t":
        return "%lld", f"(long long)({expr})"
    if ctype == "uint64_t":
        return "%llu", f"(unsigned long long)({expr})"
    if ctype == "float":
        return "%.6f", f"(double)({expr})"
    if ctype == "double":
        return "%.8f", f"(double)({expr})"
    return "%lld", f"(long long)({expr})"


def emit_check(
    lines: List[str],
    seed: int,
    func_name: str,
    side: str,
    param_label: str,
    ctype: str,
    expr: str,
    expected: Any,
    width: Optional[int] = None,
) -> None:
    lit = c_lit(ctype, expected, width)
    fmt, act_cast = fmt_spec_and_cast(ctype, expr, width)
    _, exp_cast = fmt_spec_and_cast(ctype, lit, width)
    lines.append(f"    g_abi_checks++;")
    lines.append(f"    if (({expr}) != ({lit})) {{")
    lines.append(
        f'        fprintf(stderr, "ABI_FAIL seed={seed} func={func_name} side={side} '
        f'param={param_label} expected={fmt} actual={fmt}\\n", {exp_cast}, {act_cast});'
    )
    lines.append("        exit(1);")
    lines.append("    }")


def emit_struct_checks(
    lines: List[str],
    seed: int,
    func_name: str,
    side: str,
    param_label: str,
    fields: List[Tuple],
    var_name: str,
    values: Dict[str, Any],
) -> None:
    for item in fields:
        if len(item) == 2:
            ft, fn = item
            w = None
        else:
            ft, fn, w = item
        if not fn:
            continue
        emit_check(
            lines,
            seed,
            func_name,
            side,
            f"{param_label}.{fn}",
            ft,
            f"{var_name}.{fn}",
            values[fn],
            width=w,
        )


def struct_init_expr(struct_name: str, fields: List[Tuple], values: Dict[str, Any]) -> str:
    parts = []
    for item in fields:
        if len(item) == 2:
            ft, fn = item
            w = None
        else:
            ft, fn, w = item
        if not fn:
            continue
        parts.append(f".{fn} = {c_lit(ft, values[fn], w)}")
    return f"({struct_name}){{ {', '.join(parts)} }}"


def make_struct_values(rng: random.Random, fields: List[Tuple]) -> Dict[str, Any]:
    vals: Dict[str, Any] = {}
    for item in fields:
        if len(item) == 2:
            ft, fn = item
            w = None
        else:
            ft, fn, w = item
        if not fn:
            continue
        vals[fn] = rand_val(rng, ft, w)
    return vals


def render_struct_def(name: str, fields: List[Tuple]) -> str:
    body = []
    for item in fields:
        if len(item) == 2:
            ft, fn = item
            body.append(f"    {ft} {fn};")
        else:
            ft, fn, w = item
            if w is None:
                body.append(f"    {ft} {fn};")
            elif not fn:
                body.append(f"    {ft} : {w};")
            else:
                body.append(f"    {ft} {fn} : {w};")
    return f"typedef struct {name}_s {{\n" + "\n".join(body) + f"\n}} {name};\n"


def generate_abi_triplet(
    seed: int, categories: Optional[List[str]] = None, std: str = "c99"
) -> Tuple[str, str, str, Dict[str, Any]]:
    """
    Generate deterministic (abi_common.h, caller.c, callee.c, meta) for seed.
    If categories is None, generates ALL ABI categories for `std` in one seed triplet.
    """
    rng = random.Random(seed * 2654435761 + 17)
    all_cats = ["small_struct", "large_struct", "bitfield", "deep_spill", "variadic", "callback"]
    if std in ("c11", "c17", "c2x", "c23"):
        all_cats = all_cats + ["c11_align_anon"]
    if std in ("c2x", "c23"):
        all_cats = all_cats + ["c23_fixed_enum"]
    active = set(categories or all_cats)

    hdr: List[str] = []
    if std != "c99":
        hdr.append(f"// FLAGS: -std={std}")
    hdr.extend([
        f"/* Auto-generated System V AMD64 Cross-ABI test header (seed={seed}, std={std}) */",
        "#ifndef ABI_COMMON_H",
        "#define ABI_COMMON_H",
        "#include <stdint.h>",
        "#include <stddef.h>",
        "#include <stdarg.h>",
        "#include <stdbool.h>",
        "#include <stdio.h>",
        "#include <stdlib.h>",
        "#include <string.h>",
        "",
        "extern int g_abi_checks;",
        "",
    ])

    caller_decls: List[str] = []
    caller_main: List[str] = [
        f"/* Auto-generated ABI caller (seed={seed}) */",
        '#include "abi_common.h"',
        "",
        "int g_abi_checks = 0;",
        "",
    ]
    callee_body: List[str] = [
        f"/* Auto-generated ABI callee (seed={seed}) */",
        '#include "abi_common.h"',
        "",
    ]

    struct_defs: Dict[str, List[Tuple]] = {}
    emitted_structs: set = set()

    def ensure_struct(sname: str, fields: List[Tuple]) -> None:
        if sname not in emitted_structs:
            emitted_structs.add(sname)
            struct_defs[sname] = fields
            hdr.append(render_struct_def(sname, fields))

    main_calls: List[str] = []
    meta_funcs: List[str] = []

    # ------------------------------------------------------------------
    # Category 1: Small structs (INTEGER, SSE, mixed INTEGER+SSE) pass & return
    # ------------------------------------------------------------------
    if "small_struct" in active:
        t_int = rng.choice(SMALL_INT_TEMPLATES)
        t_sse = rng.choice(SMALL_SSE_TEMPLATES)
        t_mix1 = rng.choice(SMALL_MIXED_TEMPLATES)
        t_mix2 = rng.choice([t for t in SMALL_MIXED_TEMPLATES if t[0] != t_mix1[0]])

        picked = [
            ("SInt", t_int[1]),
            ("SSse", t_sse[1]),
            ("SMixA", t_mix1[1]),
            ("SMixB", t_mix2[1]),
        ]
        for sn, fl in picked:
            ensure_struct(sn, fl)

        for idx, (ret_sn, ret_fl) in enumerate(picked):
            fn = f"abi_small_{idx}"
            meta_funcs.append(fn)
            # Mix scalars and multiple small structs in parameters
            p_specs = [
                ("int32_t", "p_i0", None, rand_val(rng, "int32_t")),
                (picked[idx][0], "p_s0", picked[idx][1], make_struct_values(rng, picked[idx][1])),
                ("double", "p_d0", None, rand_val(rng, "double")),
                (picked[(idx + 1) % 4][0], "p_s1", picked[(idx + 1) % 4][1], make_struct_values(rng, picked[(idx + 1) % 4][1])),
                ("float", "p_f0", None, rand_val(rng, "float")),
                (picked[(idx + 2) % 4][0], "p_s2", picked[(idx + 2) % 4][1], make_struct_values(rng, picked[(idx + 2) % 4][1])),
                ("int64_t", "p_q0", None, rand_val(rng, "int64_t")),
                (picked[(idx + 3) % 4][0], "p_s3", picked[(idx + 3) % 4][1], make_struct_values(rng, picked[(idx + 3) % 4][1])),
            ]
            ret_vals = make_struct_values(rng, ret_fl)
            sig = f"{ret_sn} {fn}(" + ", ".join(f"{pt} {pn}" for pt, pn, _, _ in p_specs) + ")"
            hdr.append(f"{sig};")

            callee_body.append(f"{sig} {{")
            for pt, pn, pfl, pval in p_specs:
                if pfl is None:
                    emit_check(callee_body, seed, fn, "callee", pn, pt, pn, pval)
                else:
                    emit_struct_checks(callee_body, seed, fn, "callee", pn, pfl, pn, pval)
            callee_body.append(f"    return {struct_init_expr(ret_sn, ret_fl, ret_vals)};")
            callee_body.append("}\n")

            args_c = []
            for pt, pn, pfl, pval in p_specs:
                if pfl is None:
                    args_c.append(c_lit(pt, pval))
                else:
                    args_c.append(struct_init_expr(pt, pfl, pval))
            main_calls.append(f"    {{ {ret_sn} r = {fn}({', '.join(args_c)});")
            emit_struct_checks(main_calls, seed, fn, "caller", "ret", ret_fl, "r", ret_vals)
            main_calls.append("    }")

    # ------------------------------------------------------------------
    # Category 2: Large structs (17..64B, MEMORY class, hidden sret in RDI)
    # ------------------------------------------------------------------
    if "large_struct" in active:
        t_l1 = rng.choice(LARGE_STRUCT_TEMPLATES[:4])
        t_l2 = rng.choice(LARGE_STRUCT_TEMPLATES[4:])
        ensure_struct("SLargeA", t_l1[1])
        ensure_struct("SLargeB", t_l2[1])

        for idx, (ret_sn, ret_fl, arg_sn, arg_fl) in enumerate([
            ("SLargeA", t_l1[1], "SLargeB", t_l2[1]),
            ("SLargeB", t_l2[1], "SLargeA", t_l1[1]),
        ]):
            fn = f"abi_large_{idx}"
            meta_funcs.append(fn)
            # 7 explicit integer args + 3 floats + 2 large structs so hidden sret in RDI
            # shifts the 5th->6th explicit integer arg across R9 -> stack!
            p_specs = [
                ("int64_t", "g1", None, rand_val(rng, "int64_t")),
                ("int32_t", "g2", None, rand_val(rng, "int32_t")),
                (arg_sn, "big1", arg_fl, make_struct_values(rng, arg_fl)),
                ("uint16_t", "g3", None, rand_val(rng, "uint16_t")),
                ("double", "x1", None, rand_val(rng, "double")),
                ("int8_t", "g4", None, rand_val(rng, "int8_t")),
                ("uint64_t", "g5", None, rand_val(rng, "uint64_t")),
                ("int32_t", "g6", None, rand_val(rng, "int32_t")),
                ("float", "x2", None, rand_val(rng, "float")),
                ("int64_t", "g7", None, rand_val(rng, "int64_t")),
                (ret_sn, "big2", ret_fl, make_struct_values(rng, ret_fl)),
                ("double", "x3", None, rand_val(rng, "double")),
            ]
            ret_vals = make_struct_values(rng, ret_fl)
            sig = f"{ret_sn} {fn}(" + ", ".join(f"{pt} {pn}" for pt, pn, _, _ in p_specs) + ")"
            hdr.append(f"{sig};")

            callee_body.append(f"{sig} {{")
            for pt, pn, pfl, pval in p_specs:
                if pfl is None:
                    emit_check(callee_body, seed, fn, "callee", pn, pt, pn, pval)
                else:
                    emit_struct_checks(callee_body, seed, fn, "callee", pn, pfl, pn, pval)
            callee_body.append(f"    return {struct_init_expr(ret_sn, ret_fl, ret_vals)};")
            callee_body.append("}\n")

            args_c = [
                c_lit(pt, pval) if pfl is None else struct_init_expr(pt, pfl, pval)
                for pt, pn, pfl, pval in p_specs
            ]
            main_calls.append(f"    {{ {ret_sn} r = {fn}({', '.join(args_c)});")
            emit_struct_checks(main_calls, seed, fn, "caller", "ret", ret_fl, "r", ret_vals)
            main_calls.append("    }")

    # ------------------------------------------------------------------
    # Category 3: Bitfields (signed/unsigned 1..31, :0 align, byte/word straddle)
    # ------------------------------------------------------------------
    if "bitfield" in active:
        bf_picks = rng.sample(BITFIELD_TEMPLATES, 3)
        for idx, (bf_tag, bf_fields) in enumerate(bf_picks):
            sn = f"SBf{idx}"
            ensure_struct(sn, bf_fields)
            fn = f"abi_bitfield_{idx}"
            meta_funcs.append(fn)

            in_v = make_struct_values(rng, bf_fields)
            mut_v = make_struct_values(rng, bf_fields)
            ret_v = make_struct_values(rng, bf_fields)
            extra_i = rand_val(rng, "int32_t")
            extra_d = rand_val(rng, "double")

            sig = f"{sn} {fn}({sn} byval, {sn} *byptr, int32_t tag, double dx)"
            hdr.append(f"{sig};")

            callee_body.append(f"{sig} {{")
            emit_struct_checks(callee_body, seed, fn, "callee", "byval", bf_fields, "byval", in_v)
            emit_struct_checks(callee_body, seed, fn, "callee", "byptr", bf_fields, "(*byptr)", in_v)
            emit_check(callee_body, seed, fn, "callee", "tag", "int32_t", "tag", extra_i)
            emit_check(callee_body, seed, fn, "callee", "dx", "double", "dx", extra_d)
            # Mutate *byptr fields on callee side for caller to verify!
            for item in bf_fields:
                ft, fnm, w = item
                if not fnm:
                    continue
                callee_body.append(f"    byptr->{fnm} = {c_lit(ft, mut_v[fnm], w)};")
            callee_body.append(f"    return {struct_init_expr(sn, bf_fields, ret_v)};")
            callee_body.append("}\n")

            main_calls.append(f"    {{ {sn} arg = {struct_init_expr(sn, bf_fields, in_v)};")
            main_calls.append(f"      {sn} inout = arg;")
            main_calls.append(
                f"      {sn} r = {fn}(arg, &inout, {c_lit('int32_t', extra_i)}, {c_lit('double', extra_d)});"
            )
            emit_struct_checks(main_calls, seed, fn, "caller", "inout_mut", bf_fields, "inout", mut_v)
            emit_struct_checks(main_calls, seed, fn, "caller", "ret", bf_fields, "r", ret_v)
            main_calls.append("    }")

    # ------------------------------------------------------------------
    # Category 4: Deep parameter spill (>6 GP AND >8 XMM + partial-fit 16B struct boundary)
    # ------------------------------------------------------------------
    if "deep_spill" in active:
        s_int16 = SMALL_INT_TEMPLATES[5][1]  # 16B INTEGER (needs 2 GP regs)
        s_sse16 = SMALL_SSE_TEMPLATES[5][1]  # 16B SSE (needs 2 XMM regs)
        s_mix16 = rng.choice(SMALL_MIXED_TEMPLATES)[1]
        ensure_struct("SSpillInt16", s_int16)
        ensure_struct("SSpillSse16", s_sse16)
        ensure_struct("SSpillMix16", s_mix16)

        # Function 4a: simultaneous >6 GP + >8 XMM spill with all scalar widths + structs on stack
        fn = "abi_deep_spill_all"
        meta_funcs.append(fn)
        p_specs: List[Tuple[str, str, Optional[List[Tuple]], Any]] = [
            ("int8_t", "g0", None, rand_val(rng, "int8_t")),
            ("uint8_t", "g1", None, rand_val(rng, "uint8_t")),
            ("int16_t", "g2", None, rand_val(rng, "int16_t")),
            ("uint16_t", "g3", None, rand_val(rng, "uint16_t")),
            ("int32_t", "g4", None, rand_val(rng, "int32_t")),
            # 5 GP regs used -> SSpillInt16 needs 2 GP regs -> MUST spill to stack, leaving R9 free for g5!
            ("SSpillInt16", "si_bound", s_int16, make_struct_values(rng, s_int16)),
            ("uint32_t", "g5_in_r9", None, rand_val(rng, "uint32_t")),
            ("int64_t", "g6_stk", None, rand_val(rng, "int64_t")),
            ("uint64_t", "g7_stk", None, rand_val(rng, "uint64_t")),
            ("_Bool", "g8_bool_stk", None, rand_val(rng, "_Bool")),
            ("float", "x0", None, rand_val(rng, "float")),
            ("double", "x1", None, rand_val(rng, "double")),
            ("float", "x2", None, rand_val(rng, "float")),
            ("double", "x3", None, rand_val(rng, "double")),
            ("float", "x4", None, rand_val(rng, "float")),
            ("double", "x5", None, rand_val(rng, "double")),
            ("float", "x6", None, rand_val(rng, "float")),
            # 7 XMM regs used -> SSpillSse16 needs 2 XMM regs -> MUST spill to stack, leaving XMM7 free for x7!
            ("SSpillSse16", "ss_bound", s_sse16, make_struct_values(rng, s_sse16)),
            ("double", "x7_in_xmm7", None, rand_val(rng, "double")),
            ("float", "x8_stk", None, rand_val(rng, "float")),
            ("double", "x9_stk", None, rand_val(rng, "double")),
            ("SSpillMix16", "sm_stk", s_mix16, make_struct_values(rng, s_mix16)),
            ("int32_t", "g9_tail", None, rand_val(rng, "int32_t")),
            ("double", "x10_tail", None, rand_val(rng, "double")),
        ]
        ret_v = rand_val(rng, "int64_t")
        sig = f"int64_t {fn}(" + ", ".join(f"{pt} {pn}" for pt, pn, _, _ in p_specs) + ")"
        hdr.append(f"{sig};")

        callee_body.append(f"{sig} {{")
        for pt, pn, pfl, pval in p_specs:
            if pfl is None:
                emit_check(callee_body, seed, fn, "callee", pn, pt, pn, pval)
            else:
                emit_struct_checks(callee_body, seed, fn, "callee", pn, pfl, pn, pval)
        callee_body.append(f"    return {c_lit('int64_t', ret_v)};")
        callee_body.append("}\n")

        args_c = [
            c_lit(pt, pval) if pfl is None else struct_init_expr(pt, pfl, pval)
            for pt, pn, pfl, pval in p_specs
        ]
        main_calls.append(f"    {{ int64_t r = {fn}({', '.join(args_c)});")
        emit_check(main_calls, seed, fn, "caller", "ret", "int64_t", "r", ret_v)
        main_calls.append("    }")

        # Function 4b: Randomized permutation of 18 mixed scalars + structs
        fn2 = "abi_deep_spill_rand"
        meta_funcs.append(fn2)
        p_specs2: List[Tuple[str, str, Optional[List[Tuple]], Any]] = []
        for k in range(18):
            if k in (4, 11, 16):
                pick_sn, pick_fl = rng.choice([
                    ("SSpillInt16", s_int16),
                    ("SSpillSse16", s_sse16),
                    ("SSpillMix16", s_mix16),
                ])
                p_specs2.append((pick_sn, f"p{k}", pick_fl, make_struct_values(rng, pick_fl)))
            else:
                ct, _ = rng.choice(SCALAR_TYPES)
                p_specs2.append((ct, f"p{k}", None, rand_val(rng, ct)))
        ret_d = rand_val(rng, "double")
        sig2 = f"double {fn2}(" + ", ".join(f"{pt} {pn}" for pt, pn, _, _ in p_specs2) + ")"
        hdr.append(f"{sig2};")
        callee_body.append(f"{sig2} {{")
        for pt, pn, pfl, pval in p_specs2:
            if pfl is None:
                emit_check(callee_body, seed, fn2, "callee", pn, pt, pn, pval)
            else:
                emit_struct_checks(callee_body, seed, fn2, "callee", pn, pfl, pn, pval)
        callee_body.append(f"    return {c_lit('double', ret_d)};")
        callee_body.append("}\n")
        args_c2 = [
            c_lit(pt, pval) if pfl is None else struct_init_expr(pt, pfl, pval)
            for pt, pn, pfl, pval in p_specs2
        ]
        main_calls.append(f"    {{ double r = {fn2}({', '.join(args_c2)});")
        emit_check(main_calls, seed, fn2, "caller", "ret", "double", "r", ret_d)
        main_calls.append("    }")

    # ------------------------------------------------------------------
    # Category 5: Variadic functions (va_list / va_copy spilling GP & XMM reg save areas)
    # ------------------------------------------------------------------
    if "variadic" in active:
        fn = "abi_variadic_mix"
        meta_funcs.append(fn)
        # Fixed params: 2 GP + 2 XMM; then 18 variadic args (mixed int, long, double, const char*)
        # guaranteeing overflow past 6 GP (48B) AND 8 XMM (176B) in __va_list_tag!
        f_tag = rand_val(rng, "int32_t")
        f_d0 = rand_val(rng, "double")
        f_q0 = rand_val(rng, "int64_t")
        f_d1 = rand_val(rng, "double")

        # Pattern string: 'i'=int, 'l'=long (int64_t), 'd'=double, 's'=const char*
        v_kinds = ["i", "d", "l", "d", "s", "i", "d", "l", "d", "i", "d", "l", "d", "s", "d", "l", "d", "i"]
        rng.shuffle(v_kinds)
        # Ensure at least 7 GP varargs and 8 double varargs so BOTH save areas overflow!
        v_kinds = ["i", "l", "d", "d", "s", "i", "d", "l", "d", "i", "d", "l", "d", "i", "d", "l", "d", "s", "d", "l"]
        rng.shuffle(v_kinds)
        fmt_str = "".join(v_kinds)
        v_vals: List[Tuple[str, Any]] = []
        for idx, k in enumerate(v_kinds):
            if k == "i":
                v_vals.append(("int32_t", rand_val(rng, "int32_t")))
            elif k == "l":
                v_vals.append(("int64_t", rand_val(rng, "int64_t")))
            elif k == "d":
                v_vals.append(("double", rand_val(rng, "double")))
            else:
                v_vals.append(("str", f"vstr_{seed}_{idx}"))

        ret_v = rand_val(rng, "int64_t")
        sig = f"int64_t {fn}(const char *fmt, int32_t f_tag, double f_d0, int64_t f_q0, double f_d1, ...)"
        hdr.append(f"{sig};")

        # Also test va_copy inside a helper in callee
        callee_body.append(f"static void {fn}_check_copy(va_list ap_copy) {{")
        for idx, (kt, kv) in enumerate(v_vals):
            if kt == "int32_t":
                callee_body.append(f"    int32_t c_{idx} = (int32_t)va_arg(ap_copy, int);")
                emit_check(callee_body, seed, fn + "_copy", "callee", f"va_{idx}", "int32_t", f"c_{idx}", kv)
            elif kt == "int64_t":
                callee_body.append(f"    int64_t c_{idx} = (int64_t)va_arg(ap_copy, long long);")
                emit_check(callee_body, seed, fn + "_copy", "callee", f"va_{idx}", "int64_t", f"c_{idx}", kv)
            elif kt == "double":
                callee_body.append(f"    double c_{idx} = va_arg(ap_copy, double);")
                emit_check(callee_body, seed, fn + "_copy", "callee", f"va_{idx}", "double", f"c_{idx}", kv)
            else:
                callee_body.append(f"    const char *c_{idx} = va_arg(ap_copy, const char *);")
                callee_body.append("    g_abi_checks++;")
                callee_body.append(f'    if (!c_{idx} || strcmp(c_{idx}, "{kv}") != 0) {{')
                callee_body.append(
                    f'        fprintf(stderr, "ABI_FAIL seed={seed} func={fn}_copy side=callee param=va_{idx} expected={kv} actual=%s\\n", c_{idx} ? c_{idx} : "NULL");'
                )
                callee_body.append("        exit(1);")
                callee_body.append("    }")
        callee_body.append("}\n")

        callee_body.append(f"{sig} {{")
        callee_body.append("    (void)fmt;")
        emit_check(callee_body, seed, fn, "callee", "f_tag", "int32_t", "f_tag", f_tag)
        emit_check(callee_body, seed, fn, "callee", "f_d0", "double", "f_d0", f_d0)
        emit_check(callee_body, seed, fn, "callee", "f_q0", "int64_t", "f_q0", f_q0)
        emit_check(callee_body, seed, fn, "callee", "f_d1", "double", "f_d1", f_d1)
        callee_body.append("    va_list ap, ap2;")
        callee_body.append("    va_start(ap, f_d1);")
        callee_body.append("    va_copy(ap2, ap);")
        for idx, (kt, kv) in enumerate(v_vals):
            if kt == "int32_t":
                callee_body.append(f"    int32_t v_{idx} = (int32_t)va_arg(ap, int);")
                emit_check(callee_body, seed, fn, "callee", f"va_{idx}", "int32_t", f"v_{idx}", kv)
            elif kt == "int64_t":
                callee_body.append(f"    int64_t v_{idx} = (int64_t)va_arg(ap, long long);")
                emit_check(callee_body, seed, fn, "callee", f"va_{idx}", "int64_t", f"v_{idx}", kv)
            elif kt == "double":
                callee_body.append(f"    double v_{idx} = va_arg(ap, double);")
                emit_check(callee_body, seed, fn, "callee", f"va_{idx}", "double", f"v_{idx}", kv)
            else:
                callee_body.append(f"    const char *v_{idx} = va_arg(ap, const char *);")
                callee_body.append("    g_abi_checks++;")
                callee_body.append(f'    if (!v_{idx} || strcmp(v_{idx}, "{kv}") != 0) {{')
                callee_body.append(
                    f'        fprintf(stderr, "ABI_FAIL seed={seed} func={fn} side=callee param=va_{idx} expected={kv} actual=%s\\n", v_{idx} ? v_{idx} : "NULL");'
                )
                callee_body.append("        exit(1);")
                callee_body.append("    }")
        callee_body.append(f"    {fn}_check_copy(ap2);")
        callee_body.append("    va_end(ap2);")
        callee_body.append("    va_end(ap);")
        callee_body.append(f"    return {c_lit('int64_t', ret_v)};")
        callee_body.append("}\n")

        v_args_c = [
            f'"{fmt_str}"',
            c_lit("int32_t", f_tag),
            c_lit("double", f_d0),
            c_lit("int64_t", f_q0),
            c_lit("double", f_d1),
        ]
        for kt, kv in v_vals:
            if kt == "int32_t":
                v_args_c.append(f"(int)({int(kv)})")
            elif kt == "int64_t":
                v_args_c.append(f"(long long)({int(kv)}LL)")
            elif kt == "double":
                v_args_c.append(c_lit("double", kv))
            else:
                v_args_c.append(f'"{kv}"')
        main_calls.append(f"    {{ int64_t r = {fn}({', '.join(v_args_c)});")
        emit_check(main_calls, seed, fn, "caller", "ret", "int64_t", "r", ret_v)
        main_calls.append("    }")

    # ------------------------------------------------------------------
    # Category 6: Function pointer callbacks back across the ABI boundary
    # ------------------------------------------------------------------
    if "callback" in active:
        cb_mix_fl = rng.choice(SMALL_MIXED_TEMPLATES)[1]
        cb_large_fl = rng.choice(LARGE_STRUCT_TEMPLATES)[1]
        ensure_struct("SCbMix", cb_mix_fl)
        ensure_struct("SCbLarge", cb_large_fl)

        hdr.append("typedef SCbMix (*cb_small_fn)(int32_t a, SCbMix m, double d, SCbLarge l, float f);")
        hdr.append("typedef SCbLarge (*cb_large_fn)(SCbLarge l, int64_t k, SCbMix m, double d);")

        fn = "abi_callback_dispatch"
        meta_funcs.append(fn)
        sig = f"SCbMix {fn}(cb_small_fn cb1, cb_large_fn cb2, int32_t token, double scale)"
        hdr.append(f"{sig};")

        tok_v = rand_val(rng, "int32_t")
        scale_v = rand_val(rng, "double")

        # Values callee passes into cb1 (verified in caller's cb1_impl)
        cb1_a = rand_val(rng, "int32_t")
        cb1_m = make_struct_values(rng, cb_mix_fl)
        cb1_d = rand_val(rng, "double")
        cb1_l = make_struct_values(rng, cb_large_fl)
        cb1_f = rand_val(rng, "float")
        cb1_ret = make_struct_values(rng, cb_mix_fl)

        # Values callee passes into cb2 (verified in caller's cb2_impl)
        cb2_l = make_struct_values(rng, cb_large_fl)
        cb2_k = rand_val(rng, "int64_t")
        cb2_m = make_struct_values(rng, cb_mix_fl)
        cb2_d = rand_val(rng, "double")
        cb2_ret = make_struct_values(rng, cb_large_fl)

        dispatch_ret = make_struct_values(rng, cb_mix_fl)

        # Callback implementations in caller.c
        caller_decls.append("static SCbMix cb1_impl(int32_t a, SCbMix m, double d, SCbLarge l, float f) {")
        emit_check(caller_decls, seed, "cb1_impl", "caller_cb", "a", "int32_t", "a", cb1_a)
        emit_struct_checks(caller_decls, seed, "cb1_impl", "caller_cb", "m", cb_mix_fl, "m", cb1_m)
        emit_check(caller_decls, seed, "cb1_impl", "caller_cb", "d", "double", "d", cb1_d)
        emit_struct_checks(caller_decls, seed, "cb1_impl", "caller_cb", "l", cb_large_fl, "l", cb1_l)
        emit_check(caller_decls, seed, "cb1_impl", "caller_cb", "f", "float", "f", cb1_f)
        caller_decls.append(f"    return {struct_init_expr('SCbMix', cb_mix_fl, cb1_ret)};")
        caller_decls.append("}\n")

        caller_decls.append("static SCbLarge cb2_impl(SCbLarge l, int64_t k, SCbMix m, double d) {")
        emit_struct_checks(caller_decls, seed, "cb2_impl", "caller_cb", "l", cb_large_fl, "l", cb2_l)
        emit_check(caller_decls, seed, "cb2_impl", "caller_cb", "k", "int64_t", "k", cb2_k)
        emit_struct_checks(caller_decls, seed, "cb2_impl", "caller_cb", "m", cb_mix_fl, "m", cb2_m)
        emit_check(caller_decls, seed, "cb2_impl", "caller_cb", "d", "double", "d", cb2_d)
        caller_decls.append(f"    return {struct_init_expr('SCbLarge', cb_large_fl, cb2_ret)};")
        caller_decls.append("}\n")

        # Callee invokes both callbacks and verifies their return values!
        callee_body.append(f"{sig} {{")
        emit_check(callee_body, seed, fn, "callee", "token", "int32_t", "token", tok_v)
        emit_check(callee_body, seed, fn, "callee", "scale", "double", "scale", scale_v)
        callee_body.append(
            f"    SCbMix r1 = cb1({c_lit('int32_t', cb1_a)}, "
            f"{struct_init_expr('SCbMix', cb_mix_fl, cb1_m)}, "
            f"{c_lit('double', cb1_d)}, "
            f"{struct_init_expr('SCbLarge', cb_large_fl, cb1_l)}, "
            f"{c_lit('float', cb1_f)});"
        )
        emit_struct_checks(callee_body, seed, fn, "callee", "cb1_ret", cb_mix_fl, "r1", cb1_ret)
        callee_body.append(
            f"    SCbLarge r2 = cb2({struct_init_expr('SCbLarge', cb_large_fl, cb2_l)}, "
            f"{c_lit('int64_t', cb2_k)}, "
            f"{struct_init_expr('SCbMix', cb_mix_fl, cb2_m)}, "
            f"{c_lit('double', cb2_d)});"
        )
        emit_struct_checks(callee_body, seed, fn, "callee", "cb2_ret", cb_large_fl, "r2", cb2_ret)
        callee_body.append(f"    return {struct_init_expr('SCbMix', cb_mix_fl, dispatch_ret)};")
        callee_body.append("}\n")

        main_calls.append(
            f"    {{ SCbMix r = {fn}(cb1_impl, cb2_impl, {c_lit('int32_t', tok_v)}, {c_lit('double', scale_v)});"
        )
        emit_struct_checks(main_calls, seed, fn, "caller", "ret", cb_mix_fl, "r", dispatch_ret)
        main_calls.append("    }")

    # ------------------------------------------------------------------
    # Category 7 (C11/C17/C23): _Alignas(16) fields + anonymous structs/unions
    # ------------------------------------------------------------------
    if "c11_align_anon" in active:
        c11_rng = random.Random(seed * 11400714819323198485 + 99)
        use_d_branch = c11_rng.choice([True, False])
        hdr.append(
            "typedef struct SGenC11Align_s {\n"
            "    int8_t tag;\n"
            "    _Alignas(16) double aligned_d;\n"
            "    struct {\n"
            "        int32_t anon_x;\n"
            "        union {\n"
            "            int64_t anon_q;\n"
            "            double  anon_u;\n"
            "        };\n"
            "    };\n"
            "    int32_t tail;\n"
            "} SGenC11Align;\n"
        )
        hdr.append(
            "typedef struct SGenC11Anon16_s {\n"
            "    struct {\n"
            "        int16_t a16;\n"
            "        int32_t b32;\n"
            "    };\n"
            "    union {\n"
            "        double sse_d;\n"
            "        struct { float sse_f0; float sse_f1; };\n"
            "    };\n"
            "} SGenC11Anon16;\n"
        )
        fn_c11 = "abi_c11_align_anon"
        meta_funcs.append(fn_c11)
        g_vals = [rand_val(c11_rng, "int64_t") for _ in range(5)]
        odd_stk = rand_val(c11_rng, "int32_t")

        in_tag = rand_val(c11_rng, "int8_t")
        in_ad = rand_val(c11_rng, "double")
        in_ax = rand_val(c11_rng, "int32_t")
        in_uq = rand_val(c11_rng, "int64_t")
        in_ud = rand_val(c11_rng, "double")
        in_tail = rand_val(c11_rng, "int32_t")

        a16_in = rand_val(c11_rng, "int16_t")
        b32_in = rand_val(c11_rng, "int32_t")
        sd_in = rand_val(c11_rng, "double")

        ret_tag = rand_val(c11_rng, "int8_t")
        ret_ad = rand_val(c11_rng, "double")
        ret_ax = rand_val(c11_rng, "int32_t")
        ret_uq = rand_val(c11_rng, "int64_t")
        ret_ud = rand_val(c11_rng, "double")
        ret_tail = rand_val(c11_rng, "int32_t")

        sig_c11 = (
            f"SGenC11Align {fn_c11}(int64_t g1, int64_t g2, int64_t g3, int64_t g4, int64_t g5, "
            f"SGenC11Anon16 reg_anon, int32_t odd_stk, SGenC11Align stk_aligned)"
        )
        hdr.append(f"{sig_c11};")

        callee_body.append(f"{sig_c11} {{")
        callee_body.append("    g_abi_checks++;")
        callee_body.append(
            f'    if (((uintptr_t)&stk_aligned % 16u) != 0u) {{ fprintf(stderr, "ABI_FAIL seed={seed} func={fn_c11} align16\\n"); exit(1); }}'
        )
        for gi, gv in enumerate(g_vals, 1):
            emit_check(callee_body, seed, fn_c11, "callee", f"g{gi}", "int64_t", f"g{gi}", gv)
        emit_check(callee_body, seed, fn_c11, "callee", "reg_anon.a16", "int16_t", "reg_anon.a16", a16_in)
        emit_check(callee_body, seed, fn_c11, "callee", "reg_anon.b32", "int32_t", "reg_anon.b32", b32_in)
        emit_check(callee_body, seed, fn_c11, "callee", "reg_anon.sse_d", "double", "reg_anon.sse_d", sd_in)
        emit_check(callee_body, seed, fn_c11, "callee", "odd_stk", "int32_t", "odd_stk", odd_stk)
        emit_check(callee_body, seed, fn_c11, "callee", "stk.tag", "int8_t", "stk_aligned.tag", in_tag)
        emit_check(callee_body, seed, fn_c11, "callee", "stk.aligned_d", "double", "stk_aligned.aligned_d", in_ad)
        emit_check(callee_body, seed, fn_c11, "callee", "stk.anon_x", "int32_t", "stk_aligned.anon_x", in_ax)
        if use_d_branch:
            emit_check(callee_body, seed, fn_c11, "callee", "stk.anon_u", "double", "stk_aligned.anon_u", in_ud)
            ret_u_init = f".anon_u = {c_lit('double', ret_ud)}"
        else:
            emit_check(callee_body, seed, fn_c11, "callee", "stk.anon_q", "int64_t", "stk_aligned.anon_q", in_uq)
            ret_u_init = f".anon_q = {c_lit('int64_t', ret_uq)}"
        emit_check(callee_body, seed, fn_c11, "callee", "stk.tail", "int32_t", "stk_aligned.tail", in_tail)
        callee_body.append(
            f"    return (SGenC11Align){{ .tag = {c_lit('int8_t', ret_tag)}, "
            f".aligned_d = {c_lit('double', ret_ad)}, .anon_x = {c_lit('int32_t', ret_ax)}, "
            f"{ret_u_init}, .tail = {c_lit('int32_t', ret_tail)} }};"
        )
        callee_body.append("}\n")

        in_u_init = f".anon_u = {c_lit('double', in_ud)}" if use_d_branch else f".anon_q = {c_lit('int64_t', in_uq)}"
        g_args = ", ".join(c_lit("int64_t", gv) for gv in g_vals)
        main_calls.append(
            f"    {{ SGenC11Anon16 ra = (SGenC11Anon16){{ .a16 = {c_lit('int16_t', a16_in)}, "
            f".b32 = {c_lit('int32_t', b32_in)}, .sse_d = {c_lit('double', sd_in)} }};\n"
            f"      SGenC11Align sa = (SGenC11Align){{ .tag = {c_lit('int8_t', in_tag)}, "
            f".aligned_d = {c_lit('double', in_ad)}, .anon_x = {c_lit('int32_t', in_ax)}, "
            f"{in_u_init}, .tail = {c_lit('int32_t', in_tail)} }};\n"
            f"      SGenC11Align rc11 = {fn_c11}({g_args}, ra, {c_lit('int32_t', odd_stk)}, sa);"
        )
        emit_check(main_calls, seed, fn_c11, "caller", "ret.tag", "int8_t", "rc11.tag", ret_tag)
        emit_check(main_calls, seed, fn_c11, "caller", "ret.aligned_d", "double", "rc11.aligned_d", ret_ad)
        emit_check(main_calls, seed, fn_c11, "caller", "ret.anon_x", "int32_t", "rc11.anon_x", ret_ax)
        if use_d_branch:
            emit_check(main_calls, seed, fn_c11, "caller", "ret.anon_u", "double", "rc11.anon_u", ret_ud)
        else:
            emit_check(main_calls, seed, fn_c11, "caller", "ret.anon_q", "int64_t", "rc11.anon_q", ret_uq)
        emit_check(main_calls, seed, fn_c11, "caller", "ret.tail", "int32_t", "rc11.tail", ret_tail)
        main_calls.append("    }")

    # ------------------------------------------------------------------
    # Category 8 (C23): Fixed-underlying-type enums + bool + nullptr_t across ABI
    # ------------------------------------------------------------------
    if "c23_fixed_enum" in active:
        c23_rng = random.Random(seed * 7809847782465536323 + 313)
        e8_v0 = c23_rng.randint(1, 120)
        e8_v1 = c23_rng.randint(130, 254)
        e16_v0 = c23_rng.randint(-30000, -100)
        e16_v1 = c23_rng.randint(100, 30000)
        e64_v0 = c23_rng.randint(1 << 35, 1 << 58)
        e64_v1 = c23_rng.randint(1 << 35, 1 << 58)

        hdr.append(
            f"enum GenE8 : uint8_t {{ GE8_A = {e8_v0}U, GE8_B = {e8_v1}U }};\n"
            f"enum GenE16 : int16_t {{ GE16_A = {e16_v0}, GE16_B = {e16_v1} }};\n"
            f"enum GenE64 : uint64_t {{ GE64_A = {e64_v0}ULL, GE64_B = {e64_v1}ULL }};\n"
            "typedef struct SGenEnumPack_s {\n"
            "    enum GenE8  e8;\n"
            "    bool        flag;\n"
            "    enum GenE16 e16;\n"
            "    float       f32;\n"
            "    enum GenE64 e64;\n"
            "} SGenEnumPack;\n"
        )
        fn_c23 = "abi_c23_fixed_enum_dispatch"
        meta_funcs.append(fn_c23)
        f_val = rand_val(c23_rng, "float")
        ret_f_val = rand_val(c23_rng, "float")
        b_in = c23_rng.choice([0, 1])
        b_ret = 1 - b_in

        sig_c23 = (
            f"SGenEnumPack {fn_c23}(enum GenE8 r_e8, enum GenE16 r_e16, enum GenE64 r_e64, "
            f"bool r_b, SGenEnumPack pack_in, nullptr_t stk_np, "
            f"enum GenE8 stk_e8, enum GenE16 stk_e16, enum GenE64 stk_e64, SGenEnumPack pack_stk)"
        )
        hdr.append(f"{sig_c23};")

        callee_body.append(f"{sig_c23} {{")
        emit_check(callee_body, seed, fn_c23, "callee", "r_e8", "uint8_t", "(uint8_t)r_e8", e8_v0)
        emit_check(callee_body, seed, fn_c23, "callee", "r_e16", "int16_t", "(int16_t)r_e16", e16_v0)
        emit_check(callee_body, seed, fn_c23, "callee", "r_e64", "uint64_t", "(uint64_t)r_e64", e64_v0)
        emit_check(callee_body, seed, fn_c23, "callee", "r_b", "_Bool", "(_Bool)r_b", b_in)
        emit_check(callee_body, seed, fn_c23, "callee", "pack_in.e8", "uint8_t", "(uint8_t)pack_in.e8", e8_v1)
        emit_check(callee_body, seed, fn_c23, "callee", "pack_in.flag", "_Bool", "(_Bool)pack_in.flag", b_in)
        emit_check(callee_body, seed, fn_c23, "callee", "pack_in.e16", "int16_t", "(int16_t)pack_in.e16", e16_v1)
        emit_check(callee_body, seed, fn_c23, "callee", "pack_in.f32", "float", "pack_in.f32", f_val)
        emit_check(callee_body, seed, fn_c23, "callee", "pack_in.e64", "uint64_t", "(uint64_t)pack_in.e64", e64_v1)
        emit_check(callee_body, seed, fn_c23, "callee", "stk_np", "int32_t", "(int32_t)(stk_np == nullptr)", 1)
        emit_check(callee_body, seed, fn_c23, "callee", "stk_e8", "uint8_t", "(uint8_t)stk_e8", e8_v1)
        emit_check(callee_body, seed, fn_c23, "callee", "stk_e16", "int16_t", "(int16_t)stk_e16", e16_v1)
        emit_check(callee_body, seed, fn_c23, "callee", "stk_e64", "uint64_t", "(uint64_t)stk_e64", e64_v1)
        emit_check(callee_body, seed, fn_c23, "callee", "pack_stk.e8", "uint8_t", "(uint8_t)pack_stk.e8", e8_v0)
        emit_check(callee_body, seed, fn_c23, "callee", "pack_stk.e16", "int16_t", "(int16_t)pack_stk.e16", e16_v0)
        emit_check(callee_body, seed, fn_c23, "callee", "pack_stk.e64", "uint64_t", "(uint64_t)pack_stk.e64", e64_v0)
        b_lit = "true" if b_ret else "false"
        callee_body.append(
            f"    return (SGenEnumPack){{ .e8 = GE8_A, .flag = {b_lit}, .e16 = GE16_A, "
            f".f32 = {c_lit('float', ret_f_val)}, .e64 = GE64_B }};"
        )
        callee_body.append("}\n")

        b_in_lit = "true" if b_in else "false"
        main_calls.append(
            f"    {{ SGenEnumPack pin = (SGenEnumPack){{ .e8 = GE8_B, .flag = {b_in_lit}, "
            f".e16 = GE16_B, .f32 = {c_lit('float', f_val)}, .e64 = GE64_B }};\n"
            f"      SGenEnumPack pstk = (SGenEnumPack){{ .e8 = GE8_A, .flag = {b_in_lit}, "
            f".e16 = GE16_A, .f32 = {c_lit('float', ret_f_val)}, .e64 = GE64_A }};\n"
            f"      SGenEnumPack rc23 = {fn_c23}(GE8_A, GE16_A, GE64_A, {b_in_lit}, pin, nullptr, GE8_B, GE16_B, GE64_B, pstk);"
        )
        emit_check(main_calls, seed, fn_c23, "caller", "ret.e8", "uint8_t", "(uint8_t)rc23.e8", e8_v0)
        emit_check(main_calls, seed, fn_c23, "caller", "ret.flag", "_Bool", "(_Bool)rc23.flag", b_ret)
        emit_check(main_calls, seed, fn_c23, "caller", "ret.e16", "int16_t", "(int16_t)rc23.e16", e16_v0)
        emit_check(main_calls, seed, fn_c23, "caller", "ret.f32", "float", "rc23.f32", ret_f_val)
        emit_check(main_calls, seed, fn_c23, "caller", "ret.e64", "uint64_t", "(uint64_t)rc23.e64", e64_v1)
        main_calls.append("    }")

    hdr.append("\n#endif /* ABI_COMMON_H */\n")

    caller_code = (
        "\n".join(caller_main)
        + "\n"
        + "\n".join(caller_decls)
        + "\nint main(void) {\n"
        + "\n".join(main_calls)
        + f'\n    printf("ABI_OK seed={seed} checks=%d\\n", g_abi_checks);\n'
        + "    return 0;\n}\n"
    )
    callee_code = "\n".join(callee_body) + "\n"
    header_code = "\n".join(hdr)

    meta = {"seed": seed, "categories": sorted(active), "functions": meta_funcs}
    return header_code, caller_code, callee_code, meta


# 32 curated static Cross-ABI test cases targeting specific SysV AMD64 boundary conditions
CURATED_STATIC_SPECS: List[Tuple[str, int, List[str], str]] = [
    ("case_01", 1001, ["small_struct"], "Small structs (INTEGER, SSE, mixed INTEGER+SSE) variant 1"),
    ("case_02", 1002, ["small_struct"], "Small structs (INTEGER, SSE, mixed INTEGER+SSE) variant 2"),
    ("case_03", 1003, ["small_struct"], "Small structs (INTEGER, SSE, mixed INTEGER+SSE) variant 3"),
    ("case_04", 1004, ["small_struct"], "Small structs (INTEGER, SSE, mixed INTEGER+SSE) variant 4"),
    ("case_05", 1005, ["small_struct"], "Small structs (INTEGER, SSE, mixed INTEGER+SSE) variant 5"),
    ("case_06", 1006, ["small_struct"], "Small structs (INTEGER, SSE, mixed INTEGER+SSE) variant 6"),
    ("case_07", 2001, ["large_struct"], "Large MEMORY structs (17..64B) with hidden sret pointer in RDI v1"),
    ("case_08", 2002, ["large_struct"], "Large MEMORY structs (17..64B) with hidden sret pointer in RDI v2"),
    ("case_09", 2003, ["large_struct"], "Large MEMORY structs (17..64B) with hidden sret pointer in RDI v3"),
    ("case_10", 2004, ["large_struct"], "Large MEMORY structs (17..64B) with hidden sret pointer in RDI v4"),
    ("case_11", 2005, ["large_struct"], "Large MEMORY structs (17..64B) with hidden sret pointer in RDI v5"),
    ("case_12", 3001, ["bitfield"], "Signed/unsigned bitfields (1..31b, :0 align, straddle) v1"),
    ("case_13", 3002, ["bitfield"], "Signed/unsigned bitfields (1..31b, :0 align, straddle) v2"),
    ("case_14", 3003, ["bitfield"], "Signed/unsigned bitfields (1..31b, :0 align, straddle) v3"),
    ("case_15", 3004, ["bitfield"], "Signed/unsigned bitfields (1..31b, :0 align, straddle) v4"),
    ("case_16", 3005, ["bitfield"], "Signed/unsigned bitfields (1..31b, :0 align, straddle) v5"),
    ("case_17", 4001, ["deep_spill"], "Deep spill (>6 GP, >8 XMM, 5-GP/7-XMM 16B struct boundary) v1"),
    ("case_18", 4002, ["deep_spill"], "Deep spill (>6 GP, >8 XMM, 5-GP/7-XMM 16B struct boundary) v2"),
    ("case_19", 4003, ["deep_spill"], "Deep spill (>6 GP, >8 XMM, 5-GP/7-XMM 16B struct boundary) v3"),
    ("case_20", 4004, ["deep_spill"], "Deep spill (>6 GP, >8 XMM, 5-GP/7-XMM 16B struct boundary) v4"),
    ("case_21", 4005, ["deep_spill"], "Deep spill (>6 GP, >8 XMM, 5-GP/7-XMM 16B struct boundary) v5"),
    ("case_22", 5001, ["variadic"], "Variadic va_list/va_copy overflowing GP & FP reg save areas v1"),
    ("case_23", 5002, ["variadic"], "Variadic va_list/va_copy overflowing GP & FP reg save areas v2"),
    ("case_24", 5003, ["variadic"], "Variadic va_list/va_copy overflowing GP & FP reg save areas v3"),
    ("case_25", 5004, ["variadic"], "Variadic va_list/va_copy overflowing GP & FP reg save areas v4"),
    ("case_26", 6001, ["callback"], "Cross-ABI function pointer callbacks (mixed & large structs) v1"),
    ("case_27", 6002, ["callback"], "Cross-ABI function pointer callbacks (mixed & large structs) v2"),
    ("case_28", 6003, ["callback"], "Cross-ABI function pointer callbacks (mixed & large structs) v3"),
    ("case_29", 6004, ["callback"], "Cross-ABI function pointer callbacks (mixed & large structs) v4"),
    ("case_30", 7001, ["small_struct", "large_struct", "bitfield", "deep_spill", "variadic", "callback"], "Full combined SysV ABI torture v1"),
    ("case_31", 7002, ["small_struct", "large_struct", "bitfield", "deep_spill", "variadic", "callback"], "Full combined SysV ABI torture v2"),
    ("case_32", 7003, ["small_struct", "large_struct", "bitfield", "deep_spill", "variadic", "callback"], "Full combined SysV ABI torture v3"),
]


def export_static_suite(dest_dir: Path = STATIC_ABI_DIR) -> None:
    dest_dir.mkdir(parents=True, exist_ok=True)
    existing_extra = []
    manifest_path = dest_dir / "manifest.json"
    curated_names = {c[0] for c in CURATED_STATIC_SPECS}
    if manifest_path.is_file():
        try:
            old_m = json.loads(manifest_path.read_text(encoding="utf-8"))
            existing_extra = [e for e in old_m if isinstance(e, dict) and e.get("case") not in curated_names]
        except Exception:
            existing_extra = []

    manifest = []
    for case_name, seed, cats, desc in CURATED_STATIC_SPECS:
        cdir = dest_dir / case_name
        cdir.mkdir(parents=True, exist_ok=True)
        hdr, caller, callee, meta = generate_abi_triplet(seed, categories=cats)
        (cdir / "abi_common.h").write_text(hdr, encoding="utf-8")
        (cdir / "caller.c").write_text(caller, encoding="utf-8")
        (cdir / "callee.c").write_text(callee, encoding="utf-8")
        manifest.append(
            {
                "case": case_name,
                "seed": seed,
                "categories": cats,
                "description": desc,
                "functions": meta["functions"],
            }
        )
    manifest.extend(existing_extra)
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"[fuzz_abi] Exported {len(manifest)} curated static ABI cases to {dest_dir}", flush=True)


def run_bidirectional_triplet(
    label: str,
    src_dir: str,
    work_dir: str,
    ref_drv: CompilerDriver,
    target_drv: CompilerDriver,
    run_timeout: float,
    worker_id: int,
    override_flags: Optional[Sequence[str]] = None,
    opt_levels: Optional[Sequence[str]] = None,
    mixed_opt: bool = False,
) -> Dict[str, Any]:
    """
    Compile & run a triplet bidirectionally:
      Dir A (ref -> target): ref compiles caller.c, target compiles callee.c
      Dir B (target -> ref): target compiles caller.c, ref compiles callee.c
    With --opt-levels, repeats across all specified target optimization levels against ref (-O2).
    With --mixed-opt, additionally tests intra-target mixed-optimization links:
      target (-O0) caller <-> target (-O3) callee AND target (-O3) caller <-> target (-O0) callee.
    """
    caller_c = os.path.join(src_dir, "caller.c")
    callee_c = os.path.join(src_dir, "callee.c")
    triplet_flags = list(override_flags) if override_flags is not None else parse_triplet_flags(src_dir)
    has_pthread = "-pthread" in triplet_flags or "-lpthread" in triplet_flags

    obj_cache: Dict[Tuple[str, str, str], Tuple[bool, Optional[Dict[str, Any]], str]] = {}

    def get_compiled_obj(
        role: str, unit_name: str, unit_src: str, drv: CompilerDriver, opt_fl: str
    ) -> Tuple[bool, Optional[Dict[str, Any]], str]:
        key = (role, unit_name, opt_fl)
        if key in obj_cache:
            return obj_cache[key]
        opt_tag = opt_fl[1:] if opt_fl.startswith("-") else (opt_fl or "default")
        stem = "caller" if unit_name == "caller.c" else "callee"
        out_o = os.path.join(work_dir, f"{role}_{stem}_{opt_tag}.o")
        flags = [f for f in triplet_flags if not re.match(r"^-O(?:[0123sgz]|fast)?$", f)]
        if opt_fl:
            flags.append(opt_fl)
        rc, out, err, to, _, _ = drv.compile_obj(
            unit_src, out_o, src_dir, worker_id, extra_flags=flags
        )
        if to:
            fail = {"status": "COMPILE_TIMEOUT", "unit": unit_name, "compiler": drv.compiler, "opt": opt_fl}
            obj_cache[key] = (False, fail, out_o)
            return False, fail, out_o
        if rc != 0 or not os.path.isfile(out_o):
            detail = (err or out)[-500:]
            is_vf = drv.verify and bool(
                re.search(r"verify|verifier|invariant|brace mismatch", detail, re.IGNORECASE)
            )
            fail = {
                "status": "VERIFY_FAIL" if is_vf else "COMPILE_FAIL",
                "unit": unit_name,
                "compiler": drv.compiler,
                "opt": opt_fl,
                "detail": detail,
            }
            obj_cache[key] = (False, fail, out_o)
            return False, fail, out_o
        obj_cache[key] = (True, None, out_o)
        return True, None, out_o

    def eval_link_pair(
        dir_name: str,
        caller_role: str,
        caller_drv: CompilerDriver,
        caller_opt: str,
        callee_role: str,
        callee_drv: CompilerDriver,
        callee_opt: str,
    ) -> Dict[str, Any]:
        ok_c, err_c, c_o = get_compiled_obj(caller_role, "caller.c", caller_c, caller_drv, caller_opt)
        if not ok_c:
            assert err_c is not None
            return {"dir": dir_name, **err_c}
        ok_e, err_e, e_o = get_compiled_obj(callee_role, "callee.c", callee_c, callee_drv, callee_opt)
        if not ok_e:
            assert err_e is not None
            return {"dir": dir_name, **err_e}

        safe_name = re.sub(r"[^A-Za-z0-9_]+", "_", dir_name)
        exe = os.path.join(work_dir, f"abi_{safe_name}.bin")
        link_cmd = [ref_drv.compiler_bin, c_o, e_o] + (["-pthread"] if has_pthread else []) + ["-o", exe, "-lm"]
        rc, out, err, to, _ = run_cmd(link_cmd, timeout=ref_drv.compile_timeout)
        if to or rc != 0 or not os.path.isfile(exe):
            return {"dir": dir_name, "status": "LINK_FAIL", "detail": (err or out)[-500:]}

        rc, out, err, to, r_dt = run_cmd([exe], timeout=run_timeout)
        if to:
            return {"dir": dir_name, "status": "RUN_TIMEOUT", "run_s": round(r_dt, 4)}
        if rc != 0:
            status = "ABI_MISMATCH" if "ABI_FAIL" in err else "RUN_CRASH"
            return {"dir": dir_name, "status": status, "rc": rc, "detail": (err or out).strip()[-500:]}
        if "ABI_OK" not in out:
            return {"dir": dir_name, "status": "ABI_MISMATCH", "detail": f"Missing ABI_OK: {out[:200]}"}
        return {"dir": dir_name, "status": "PASS", "run_s": round(r_dt, 4), "stdout": out.strip()}

    # Legacy fast path when neither --opt-levels nor --mixed-opt is passed
    if not opt_levels and not mixed_opt:
        dir_a = eval_link_pair("ref_to_target", "ref", ref_drv, "", "tgt", target_drv, "")
        dir_b = eval_link_pair("target_to_ref", "tgt", target_drv, "", "ref", ref_drv, "")
        passed = (dir_a["status"] == "PASS") and (dir_b["status"] == "PASS")
        return {
            "label": label,
            "status": "PASS" if passed else "FAIL",
            "dir_a": dir_a,
            "dir_b": dir_b,
            "links": [dir_a, dir_b],
        }

    links: List[Dict[str, Any]] = []
    dir_a_list: List[Dict[str, Any]] = []
    dir_b_list: List[Dict[str, Any]] = []

    active_opts = list(opt_levels) if opt_levels else [""]
    for opt_fl in active_opts:
        sfx = f"@{opt_fl}" if opt_fl else ""
        da = eval_link_pair(f"ref_to_target{sfx}", "ref", ref_drv, "-O2", "tgt", target_drv, opt_fl)
        db = eval_link_pair(f"target_to_ref{sfx}", "tgt", target_drv, opt_fl, "ref", ref_drv, "-O2")
        dir_a_list.append(da)
        dir_b_list.append(db)
        links.extend([da, db])

    mixed_links: List[Dict[str, Any]] = []
    if mixed_opt:
        m03 = eval_link_pair("mixed_target_O0_to_O3", "tgt", target_drv, "-O0", "tgt", target_drv, "-O3")
        m30 = eval_link_pair("mixed_target_O3_to_O0", "tgt", target_drv, "-O3", "tgt", target_drv, "-O0")
        mixed_links.extend([m03, m30])
        links.extend(mixed_links)

    passed = all(lnk["status"] == "PASS" for lnk in links)
    rep_dir_a = next((d for d in dir_a_list if d["status"] != "PASS"), dir_a_list[0])
    rep_dir_b = next((d for d in dir_b_list if d["status"] != "PASS"), dir_b_list[0])
    if rep_dir_a["status"] == "PASS" and rep_dir_b["status"] == "PASS" and mixed_links:
        bad_mix = next((m for m in mixed_links if m["status"] != "PASS"), None)
        if bad_mix is not None:
            rep_dir_a = bad_mix

    return {
        "label": label,
        "status": "PASS" if passed else "FAIL",
        "dir_a": rep_dir_a,
        "dir_b": rep_dir_b,
        "links": links,
        "mixed_links": mixed_links,
    }


def run_seed_job(
    seed: int,
    ref_drv: CompilerDriver,
    target_drv: CompilerDriver,
    run_timeout: float,
    tmp_root: str,
    out_dir: str,
    worker_id: int,
    std: str = "c99",
    opt_levels: Optional[Sequence[str]] = None,
    mixed_opt: bool = False,
) -> Dict[str, Any]:
    sdir = os.path.join(tmp_root, f"seed_{seed}")
    os.makedirs(sdir, exist_ok=True)
    try:
        hdr, caller, callee, meta = generate_abi_triplet(seed, std=std)
        with open(os.path.join(sdir, "abi_common.h"), "w", encoding="utf-8") as f:
            f.write(hdr)
        with open(os.path.join(sdir, "caller.c"), "w", encoding="utf-8") as f:
            f.write(caller)
        with open(os.path.join(sdir, "callee.c"), "w", encoding="utf-8") as f:
            f.write(callee)

        res = run_bidirectional_triplet(
            f"seed_{seed}",
            sdir,
            sdir,
            ref_drv,
            target_drv,
            run_timeout,
            worker_id,
            override_flags=[f"-std={std}"],
            opt_levels=opt_levels,
            mixed_opt=mixed_opt,
        )
        res["seed"] = seed
        if res["status"] != "PASS":
            save_dir = os.path.join(out_dir, f"seed_{seed}")
            os.makedirs(save_dir, exist_ok=True)
            for fname in ("abi_common.h", "caller.c", "callee.c"):
                shutil.copy2(os.path.join(sdir, fname), os.path.join(save_dir, fname))
            with open(os.path.join(save_dir, "result.json"), "w", encoding="utf-8") as jf:
                json.dump(res, jf, indent=2)
            res["saved_dir"] = save_dir
        return res
    finally:
        shutil.rmtree(sdir, ignore_errors=True)


def run_static_case_job(
    case_dir: Path,
    ref_drv: CompilerDriver,
    target_drv: CompilerDriver,
    run_timeout: float,
    tmp_root: str,
    worker_id: int,
    opt_levels: Optional[Sequence[str]] = None,
    mixed_opt: bool = False,
) -> Dict[str, Any]:
    wdir = os.path.join(tmp_root, case_dir.name)
    os.makedirs(wdir, exist_ok=True)
    try:
        return run_bidirectional_triplet(
            case_dir.name,
            str(case_dir),
            wdir,
            ref_drv,
            target_drv,
            run_timeout,
            worker_id,
            opt_levels=opt_levels,
            mixed_opt=mixed_opt,
        )
    finally:
        shutil.rmtree(wdir, ignore_errors=True)


def build_arg_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description="System V AMD64 Cross-ABI Bidirectional Differential Fuzzer & Static Suite."
    )
    p.add_argument(
        "--compiler",
        choices=["gcc", "clang", "gpucc", "gpucc-client"],
        default="clang",
        help="Target compiler to cross-test against reference (default: clang)",
    )
    p.add_argument("--compiler-bin", default=None, help="Explicit path to target compiler binary")
    p.add_argument(
        "--ref-compiler",
        "--ref",
        dest="ref_compiler",
        choices=["gcc", "clang"],
        default="gcc",
        help="Golden reference compiler (default: gcc)",
    )
    p.add_argument(
        "--std",
        choices=["c99", "c11", "c17", "c2x", "c23"],
        default="c99",
        help="C standard for random ABI generator (default: c99; c11/c17 add _Alignas & anon structs/unions; c2x/c23 add fixed enums, bool, nullptr_t)",
    )
    p.add_argument("--daemon-sock", default=None, help="Unix socket path for gpucc-client")
    p.add_argument(
        "--daemons",
        type=int,
        default=1,
        help="Shared gpucc daemon count when --daemon-sock is omitted (default: 1, capped at 2)",
    )
    p.add_argument("--verify", action="store_true", help="Pass --verify to gpucc/gpucc-client")
    p.add_argument(
        "--opt-levels",
        default="",
        help="Comma-separated target optimization levels (e.g. O0,O2,O3) tested bidirectionally against ref (-O2)",
    )
    p.add_argument(
        "--mixed-opt",
        action="store_true",
        help="Also verify intra-target mixed-optimization links (target -O0 caller <-> target -O3 callee and vice versa)",
    )
    p.add_argument("--seeds", type=int, default=None, help="Number of random seeds (default: 100 when --static-suite is omitted)")
    p.add_argument("--seed-start", type=int, default=1, help="Starting seed integer (default: 1)")
    p.add_argument("--jobs", type=int, default=16, help="Parallel worker count (default: 16)")
    p.add_argument(
        "--static-suite",
        action="store_true",
        help="Run the 36 curated static Cross-ABI cases in tests/abi/",
    )
    p.add_argument(
        "--export-static",
        action="store_true",
        help="Export/regenerate the curated C99 static Cross-ABI cases into tests/abi/",
    )
    p.add_argument(
        "--compile-timeout", type=float, default=10.0, help="Compile timeout in seconds (default: 10)"
    )
    p.add_argument(
        "--run-timeout", type=float, default=2.0, help="Execution timeout in seconds (default: 2)"
    )
    p.add_argument(
        "--out-dir",
        default="/tmp/gpucc_phase2_abi",
        help="Directory to save failing ABI triplets",
    )
    p.add_argument("--json-out", default=None, help="Write JSON summary report to this path")
    return p


def _coalesce_hyphen_args(raw_argv: Sequence[str]) -> List[str]:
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
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2
    links_per_case = (2 * (len(opt_levels) if opt_levels else 1)) + (2 if args.mixed_opt else 0)
    explicit_seeds = args.seeds is not None
    num_seeds = args.seeds if args.seeds is not None else (0 if args.static_suite else 100)

    if args.export_static:
        export_static_suite(STATIC_ABI_DIR)
        if not args.static_suite and not explicit_seeds:
            return 0
        if not args.static_suite and num_seeds == 0:
            return 0

    ref_drv = CompilerDriver(
        compiler=args.ref_compiler,
        compiler_bin=None,
        daemon_sock=None,
        verify=False,
        compile_timeout=args.compile_timeout,
        default_std=args.std,
    )
    target_drv = CompilerDriver(
        compiler=args.compiler,
        compiler_bin=args.compiler_bin,
        daemon_sock=args.daemon_sock,
        verify=args.verify,
        compile_timeout=args.compile_timeout,
        daemons=args.daemons,
        default_std=args.std,
    )

    tmp_root = tempfile.mkdtemp(prefix=f"gpucc_phase2_abi_{os.getpid()}_")
    t0 = time.perf_counter()

    try:
        target_drv.prewarm_daemons(tmp_root)
        results: List[Dict[str, Any]] = []
        opt_tag = ""
        if opt_levels:
            opt_tag += f" opt_levels={','.join(opt_levels)}"
        if args.mixed_opt:
            opt_tag += " mixed_opt=O0<->O3"

        if args.static_suite:
            if not (STATIC_ABI_DIR / "manifest.json").is_file():
                export_static_suite(STATIC_ABI_DIR)
            cases = sorted([p for p in STATIC_ABI_DIR.iterdir() if p.is_dir() and p.name.startswith("case_")])
            mode_label = f"static-suite ({len(cases)} cases, {links_per_case * len(cases)} directional links)"
            print(
                f"[fuzz_abi] ref={args.ref_compiler} <-> target={args.compiler} ({target_drv.compiler_bin}) "
                f"mode={mode_label}{opt_tag} jobs={args.jobs}",
                flush=True,
            )
            max_w = max(1, args.jobs)
            slot_q: "queue.Queue[int]" = queue.Queue()
            for wid in range(max_w):
                slot_q.put(wid)

            def _run_static(cdir: Path) -> Dict[str, Any]:
                wid = slot_q.get()
                try:
                    return run_static_case_job(
                        cdir,
                        ref_drv,
                        target_drv,
                        args.run_timeout,
                        tmp_root,
                        wid,
                        opt_levels=opt_levels,
                        mixed_opt=args.mixed_opt,
                    )
                finally:
                    slot_q.put(wid)

            static_results: List[Dict[str, Any]] = []
            with concurrent.futures.ThreadPoolExecutor(max_workers=max_w) as ex:
                futs = [ex.submit(_run_static, cdir) for cdir in cases]
                for fut in concurrent.futures.as_completed(futs):
                    res = fut.result()
                    static_results.append(res)
                    if res["status"] != "PASS":
                        bad_lnks = [
                            f"{l['dir']}={l['status']}" for l in res.get("links", []) if l["status"] != "PASS"
                        ]
                        print(
                            f"  [FAIL] {res['label']} {' '.join(bad_lnks)}",
                            flush=True,
                        )
            static_results.sort(key=lambda r: r["label"])
            results.extend(static_results)

        if num_seeds > 0:
            seeds = list(range(args.seed_start, args.seed_start + num_seeds))
            mode_label = f"fuzz std={args.std} seeds={args.seed_start}..{args.seed_start + num_seeds - 1} ({num_seeds} seeds, {links_per_case * num_seeds} directional links)"
            print(
                f"[fuzz_abi] ref={args.ref_compiler} <-> target={args.compiler} ({target_drv.compiler_bin}) "
                f"mode={mode_label}{opt_tag} jobs={args.jobs}",
                flush=True,
            )
            max_w = max(1, args.jobs)
            slot_q2: "queue.Queue[int]" = queue.Queue()
            for wid in range(max_w):
                slot_q2.put(wid)

            def _run_seed(seed: int) -> Dict[str, Any]:
                wid = slot_q2.get()
                try:
                    return run_seed_job(
                        seed,
                        ref_drv,
                        target_drv,
                        args.run_timeout,
                        tmp_root,
                        args.out_dir,
                        wid,
                        std=args.std,
                        opt_levels=opt_levels,
                        mixed_opt=args.mixed_opt,
                    )
                finally:
                    slot_q2.put(wid)

            seed_results: List[Dict[str, Any]] = []
            with concurrent.futures.ThreadPoolExecutor(max_workers=max_w) as ex:
                futs = [ex.submit(_run_seed, seed) for seed in seeds]
                done_n = 0
                pass_n = 0
                for fut in concurrent.futures.as_completed(futs):
                    res = fut.result()
                    seed_results.append(res)
                    done_n += 1
                    if res["status"] == "PASS":
                        pass_n += 1
                    else:
                        bad_lnks = [
                            f"{l['dir']}={l['status']}({str(l.get('detail',''))[:60]})"
                            for l in res.get("links", [])
                            if l["status"] != "PASS"
                        ]
                        print(f"  [FAIL] {res['label']} {' '.join(bad_lnks)}", flush=True)
                    if done_n % max(1, min(50, len(seeds) // 4 or 1)) == 0 or done_n == len(seeds):
                        print(f"  progress {done_n}/{len(seeds)}: PASS={pass_n}/{done_n}", flush=True)
            seed_results.sort(key=lambda r: r["seed"])
            results.extend(seed_results)

        wall_s = round(time.perf_counter() - t0, 3)
        total_cases = len(results)
        pass_cases = sum(1 for r in results if r["status"] == "PASS")
        dir_a_pass = sum(1 for r in results if r["dir_a"]["status"] == "PASS")
        dir_b_pass = sum(1 for r in results if r["dir_b"]["status"] == "PASS")
        total_dirs = sum(len(r.get("links", [r["dir_a"], r["dir_b"]])) for r in results)
        pass_dirs = sum(
            sum(1 for l in r.get("links", [r["dir_a"], r["dir_b"]]) if l["status"] == "PASS")
            for r in results
        )
        mixed_total = sum(len(r.get("mixed_links", [])) for r in results)
        mixed_pass = sum(
            sum(1 for l in r.get("mixed_links", []) if l["status"] == "PASS")
            for r in results
        )

        dir_breakdown: Counter = Counter()
        for r in results:
            for l in r.get("links", [r["dir_a"], r["dir_b"]]):
                dir_breakdown[f"{l['dir']}:{l['status']}"] += 1

        failures = [r for r in results if r["status"] != "PASS"]
        summary = {
            "ref_compiler": args.ref_compiler,
            "target_compiler": args.compiler,
            "target_bin": target_drv.compiler_bin,
            "std": args.std,
            "opt_levels": opt_levels,
            "mixed_opt": args.mixed_opt,
            "static_suite": args.static_suite,
            "total_cases": total_cases,
            "pass_cases": pass_cases,
            "total_directional_links": total_dirs,
            "pass_directional_links": pass_dirs,
            "mixed_opt_links_total": mixed_total,
            "mixed_opt_links_pass": mixed_pass,
            "dir_a_pass": dir_a_pass,
            "dir_b_pass": dir_b_pass,
            "pass_rate_pct": round(100.0 * pass_cases / max(1, total_cases), 2),
            "breakdown": dict(dir_breakdown),
            "wall_s": wall_s,
            "failures": failures,
        }

        mix_note = f" | MIXED_O0_O3={mixed_pass}/{mixed_total}" if args.mixed_opt else ""
        print(
            f"\n[fuzz_abi] SUMMARY: CASES={pass_cases}/{total_cases} ({summary['pass_rate_pct']}%) | "
            f"LINKS={pass_dirs}/{total_dirs}{mix_note} | "
            f"wall={wall_s}s",
            flush=True,
        )

        if args.json_out:
            os.makedirs(os.path.dirname(os.path.abspath(args.json_out)), exist_ok=True)
            with open(args.json_out, "w", encoding="utf-8") as jf:
                json.dump(summary, jf, indent=2)

        return 0 if pass_cases == total_cases and total_cases > 0 else 1
    finally:
        shutil.rmtree(tmp_root, ignore_errors=True)
        target_drv.cleanup()


if __name__ == "__main__":
    sys.exit(main())
