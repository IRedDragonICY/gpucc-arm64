#!/usr/bin/env python3
"""
4-Dimensional Generated-Code Quality & Compile-Speed Benchmark Suite for gpucc.

Measures across microbenchmarks (tests/opt_benchmarks/*.c) and real-world C99 apps
(zlib, lua, zstd, mbedtls, sqlite):
  1. 100% Deterministic Output / 64-bit Checksum Correctness
  2. GPU / CPU Compilation Speed (ms, best & median)
  3. Generated Machine-Code Size (.text bytes) + optional Live IR Op Count
  4. Generated x86-64 Execution Runtime (ms), Speedup vs gpucc -O0, & Ratio vs gcc -O2

Pure Python 3.12 stdlib, zero third-party dependencies.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import glob
import json
import math
import os
import re
import shutil
import signal
import statistics
import struct
import subprocess
import sys
import threading
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent


def find_main_repo_root(worktree_root: Path) -> Path:
    dot_git = worktree_root / ".git"
    if dot_git.is_file():
        try:
            first = dot_git.read_text(encoding="utf-8").splitlines()[0].strip()
            if first.startswith("gitdir:"):
                raw = first.split(":", 1)[1].strip()
                gdir = Path(raw) if os.path.isabs(raw) else (worktree_root / raw).resolve()
                parts = gdir.parts
                for idx in range(len(parts) - 1):
                    if parts[idx] == ".git" and parts[idx + 1] == "worktrees":
                        return Path(*parts[:idx])
        except OSError:
            pass
    return worktree_root


MAIN_ROOT = find_main_repo_root(REPO_ROOT)

DEFAULT_MODES = "gpucc:-O0,gpucc:-O1,gpucc:-O2,gpucc:-O3,gcc:-O0,gcc:-O2,clang:-O2"
IR_OP_RE = re.compile(r"^\s*\d+:\s+(IR_[A-Z0-9_]+)\b")
NON_LIVE_IR_OPS = frozenset({"IR_NOP", "IR_CLABEL", "IR_ASM_BARRIER"})


# ---------------------------------------------------------------------------
# Safe Process-Group Subprocess Runner (NEVER uses pkill)
# ---------------------------------------------------------------------------

@dataclass
class CmdResult:
    returncode: int
    stdout: str
    stderr: str
    timed_out: bool
    elapsed_ms: float


def run_cmd(
    cmd: Sequence[str],
    timeout_s: float = 120.0,
    cwd: Optional[str] = None,
    env: Optional[Dict[str, str]] = None,
    input_str: Optional[str] = None,
) -> CmdResult:
    t0 = time.perf_counter()
    try:
        proc = subprocess.Popen(
            list(cmd),
            stdin=subprocess.PIPE if input_str is not None else subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            cwd=cwd,
            env=env,
            text=True,
            errors="replace",
            start_new_session=True,
        )
    except FileNotFoundError as exc:
        dt_ms = (time.perf_counter() - t0) * 1000.0
        return CmdResult(127, "", str(exc), False, dt_ms)

    try:
        out, err = proc.communicate(input=input_str, timeout=timeout_s)
        dt_ms = (time.perf_counter() - t0) * 1000.0
        return CmdResult(proc.returncode, out or "", err or "", False, dt_ms)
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
            out, err = "", "timeout (killpg drain expired)"
        dt_ms = (time.perf_counter() - t0) * 1000.0
        return CmdResult(-9, out or "", err or "", True, dt_ms)


# ---------------------------------------------------------------------------
# Pure-Python ELF64 .text Section Byte Parser (with `readelf`/`size` fallback)
# ---------------------------------------------------------------------------

def elf64_exec_text_bytes(obj_path: str) -> int:
    """Return total SHF_EXECINSTR (.text / .text.*) bytes in an ELF64 .o file."""
    try:
        with open(obj_path, "rb") as f:
            data = f.read()
        if len(data) >= 64 and data[:4] == b"\x7fELF" and data[4] == 2 and data[5] == 1:
            e_shoff, = struct.unpack_from("<Q", data, 40)
            e_shentsize, e_shnum = struct.unpack_from("<HH", data, 58)
            if e_shoff > 0 and e_shentsize >= 64 and e_shoff + e_shentsize * e_shnum <= len(data):
                total = 0
                SHF_EXECINSTR = 0x4
                SHT_NOBITS = 8
                for i in range(e_shnum):
                    off = e_shoff + i * e_shentsize
                    _, sh_type, sh_flags, _, _, sh_size = struct.unpack_from("<IIQQQQ", data, off)
                    if (sh_flags & SHF_EXECINSTR) != 0 and sh_type != SHT_NOBITS:
                        total += int(sh_size)
                return total
    except OSError:
        pass

    res = run_cmd(["size", obj_path], timeout_s=10.0)
    if res.returncode == 0:
        lines = res.stdout.splitlines()
        if len(lines) >= 2:
            parts = lines[1].split()
            if parts:
                return int(parts[0])
    raise RuntimeError(f"Unable to parse .text bytes from {obj_path}")


def sum_objs_text_bytes(objs: Sequence[str]) -> int:
    return sum(elf64_exec_text_bytes(o) for o in objs)


# ---------------------------------------------------------------------------
# Compiler Mode Representation
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class ModeSpec:
    label: str       # e.g. "gpucc:-O2"
    compiler: str    # "gpucc" | "gpucc-client" | "gcc" | "clang"
    opt_flag: str    # "-O0" | "-O1" | "-O2" | "-O3" | "-Os"

    @property
    def is_gpu(self) -> bool:
        return self.compiler in ("gpucc", "gpucc-client")

    @property
    def safe_tag(self) -> str:
        return re.sub(r"[^A-Za-z0-9_.-]+", "_", self.label)


def parse_modes(csv_modes: str) -> List[ModeSpec]:
    specs: List[ModeSpec] = []
    seen = set()
    for raw in csv_modes.split(","):
        tok = raw.strip()
        if not tok:
            continue
        if ":" in tok:
            comp, opt = tok.split(":", 1)
        elif "_" in tok:
            comp, opt = tok.split("_", 1)
        else:
            comp, opt = tok, "-O0"
        comp = comp.strip()
        opt = opt.strip()
        if comp not in ("gpucc", "gpucc-client", "gcc", "clang"):
            raise ValueError(
                f"Unsupported compiler '{comp}' in mode '{tok}' "
                "(expected gpucc, gpucc-client, gcc, or clang)"
            )
        if not opt.startswith("-O"):
            raise ValueError(f"Invalid optimization flag '{opt}' in mode '{tok}' (expected -O0/-O1/-O2/-O3/-Os)")
        label = f"{comp}:{opt}"
        if label not in seen:
            seen.add(label)
            specs.append(ModeSpec(label=label, compiler=comp, opt_flag=opt))
    if not specs:
        raise ValueError("No valid modes specified in --modes")
    return specs


# ---------------------------------------------------------------------------
# Benchmark Target Definitions (Micro + Real-World Apps)
# ---------------------------------------------------------------------------

@dataclass
class BenchTarget:
    name: str
    suite: str                 # "micro" | "apps"
    sources: List[str]
    common_flags: List[str]
    cpu_std_flag: str
    link_flags: List[str]
    harness_src: Optional[str] = None
    run_args_full: Tuple[str, ...] = ()
    run_args_quick: Tuple[str, ...] = ()
    stdin_full: Optional[str] = None
    stdin_quick: Optional[str] = None


def discover_micro_targets(repo_root: Path) -> List[BenchTarget]:
    bench_dir = repo_root / "tests" / "opt_benchmarks"
    c_files = sorted(bench_dir.glob("*.c"))
    targets: List[BenchTarget] = []
    for cf in c_files:
        targets.append(
            BenchTarget(
                name=cf.stem,
                suite="micro",
                sources=[str(cf)],
                common_flags=[],
                cpu_std_flag="-std=c11",
                link_flags=[],
                harness_src=None,
                run_args_full=(),
                run_args_quick=("8",),
            )
        )
    return targets


def write_app_harnesses(tmp_dir: Path, quick: bool) -> Dict[str, str]:
    mb_z = 1 if quick else 4
    mb_sha = 2 if quick else 16
    paths: Dict[str, str] = {}

    zlib_c = tmp_dir / "app_zlib_harness.c"
    zlib_c.write_text(
        f"""
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "zlib.h"
int main(void) {{
    size_t N = (size_t){mb_z} * 1024u * 1024u;
    unsigned char *src = (unsigned char *)malloc(N);
    unsigned char *dst = (unsigned char *)malloc(N + 65536u);
    unsigned char *chk = (unsigned char *)malloc(N);
    if (!src || !dst || !chk) return 2;
    for (size_t i = 0; i < N; i++) src[i] = (unsigned char)((i * 31u + (i >> 7)) & 0x3Fu);
    uLongf dlen = (uLongf)(N + 65536u), clen = (uLongf)N;
    if (compress2(dst, &dlen, src, (uLong)N, 6) != Z_OK) return 1;
    if (uncompress(chk, &clen, dst, dlen) != Z_OK) return 1;
    if (clen != (uLongf)N || memcmp(src, chk, N) != 0) return 1;
    printf("APP zlib {mb_z}MB->%lu OK\\n", (unsigned long)dlen);
    free(src); free(dst); free(chk);
    return 0;
}}
""",
        encoding="utf-8",
    )
    paths["zlib"] = str(zlib_c)

    zstd_c = tmp_dir / "app_zstd_harness.c"
    zstd_c.write_text(
        f"""
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "zstd.h"
int main(void) {{
    size_t N = (size_t){mb_z} * 1024u * 1024u;
    unsigned char *src = (unsigned char *)malloc(N);
    unsigned char *dst = (unsigned char *)malloc(N + 65536u);
    unsigned char *chk = (unsigned char *)malloc(N);
    if (!src || !dst || !chk) return 2;
    for (size_t i = 0; i < N; i++) src[i] = (unsigned char)((i * 31u + (i >> 7)) & 0x3Fu);
    size_t csz = ZSTD_compress(dst, N + 65536u, src, N, 3);
    if (ZSTD_isError(csz)) return 1;
    size_t dsz = ZSTD_decompress(chk, N, dst, csz);
    if (dsz != N || memcmp(src, chk, N) != 0) return 1;
    printf("APP zstd {mb_z}MB->%zu OK\\n", csz);
    free(src); free(dst); free(chk);
    return 0;
}}
""",
        encoding="utf-8",
    )
    paths["zstd"] = str(zstd_c)

    mbed_c = tmp_dir / "app_mbedtls_harness.c"
    mbed_c.write_text(
        f"""
#include <stdio.h>
#include <stdlib.h>
#include "mbedtls/sha256.h"
int main(void) {{
    size_t N = (size_t){mb_sha} * 1024u * 1024u;
    unsigned char *buf = (unsigned char *)malloc(N);
    if (!buf) return 2;
    for (size_t i = 0; i < N; i++) buf[i] = (unsigned char)((i * 17u + (i >> 5)) & 0xFFu);
    unsigned char out[32];
    if (mbedtls_sha256_ret(buf, N, out, 0) != 0) return 1;
    printf("APP mbedtls sha256_{mb_sha}MB=%02x%02x%02x%02x%02x%02x%02x%02x OK\\n",
           out[0], out[1], out[2], out[3], out[4], out[5], out[6], out[7]);
    free(buf);
    return 0;
}}
""",
        encoding="utf-8",
    )
    paths["mbedtls"] = str(mbed_c)
    return paths


def discover_app_targets(bench_root: Path, tmp_dir: Path, quick: bool) -> List[BenchTarget]:
    if not bench_root.is_dir():
        raise FileNotFoundError(
            f"Benchmarks directory not found at {bench_root}. Run scripts/fetch_benchmarks.sh first."
        )
    harnesses = write_app_harnesses(tmp_dir, quick=quick)
    targets: List[BenchTarget] = []

    # 1. zlib 1.3.1
    zdir = bench_root / "zlib-1.3.1"
    if zdir.is_dir():
        zfiles = sorted(
            str(p) for p in zdir.glob("*.c") if p.name not in ("example.c", "minigzip.c")
        )
        targets.append(
            BenchTarget(
                name="zlib",
                suite="apps",
                sources=zfiles,
                common_flags=[f"-I{zdir}", "-DHAVE_UNISTD_H", "-D_LARGEFILE64_SOURCE=1"],
                cpu_std_flag="-std=c99",
                link_flags=[],
                harness_src=harnesses["zlib"],
            )
        )

    # 2. Lua 5.4.7
    ldir = bench_root / "lua-5.4.7" / "src"
    if ldir.is_dir():
        lfiles = sorted(str(p) for p in ldir.glob("*.c") if p.name != "luac.c")
        lua_expr_full = (
            "local function fib(n) if n<2 then return n end return fib(n-1)+fib(n-2) end "
            "print('APP lua fib31=' .. tostring(fib(31)) .. ' OK')"
        )
        lua_expr_quick = (
            "local function fib(n) if n<2 then return n end return fib(n-1)+fib(n-2) end "
            "print('APP lua fib26=' .. tostring(fib(26)) .. ' OK')"
        )
        targets.append(
            BenchTarget(
                name="lua",
                suite="apps",
                sources=lfiles,
                common_flags=[f"-I{ldir}", "-DLUA_USE_POSIX"],
                cpu_std_flag="-std=c99",
                link_flags=["-lm"],
                run_args_full=("-e", lua_expr_full),
                run_args_quick=("-e", lua_expr_quick),
            )
        )

    # 3. zstd 1.5.6
    zsdir = bench_root / "zstd-1.5.6" / "lib"
    if zsdir.is_dir():
        zsfiles = sorted(
            str(p) for p in zsdir.rglob("*.c") if "/legacy/" not in str(p)
        )
        targets.append(
            BenchTarget(
                name="zstd",
                suite="apps",
                sources=zsfiles,
                common_flags=[
                    f"-I{zsdir}",
                    f"-I{zsdir / 'common'}",
                    "-DZSTD_DISABLE_ASM",
                    "-DXXH_NAMESPACE=ZSTD_",
                ],
                cpu_std_flag="-std=c99",
                link_flags=["-lpthread"],
                harness_src=harnesses["zstd"],
            )
        )

    # 4. mbedTLS 2.28.9
    mdir = bench_root / "mbedtls-2.28.9"
    if (mdir / "library").is_dir():
        mfiles = sorted(str(p) for p in (mdir / "library").glob("*.c"))
        targets.append(
            BenchTarget(
                name="mbedtls",
                suite="apps",
                sources=mfiles,
                common_flags=[
                    f"-I{mdir / 'include'}",
                    f"-I{mdir / 'library'}",
                    "-D_POSIX_C_SOURCE=200112L",
                ],
                cpu_std_flag="-std=c99",
                link_flags=[],
                harness_src=harnesses["mbedtls"],
            )
        )

    # 5. SQLite 3.47
    sdir = bench_root / "sqlite-amalgamation-3470200"
    if sdir.is_dir():
        sfiles = [str(sdir / "sqlite3.c"), str(sdir / "shell.c")]

        def _make_sql(nrows: int) -> str:
            return (
                "CREATE TABLE t(id INTEGER PRIMARY KEY, k INTEGER, v TEXT);\n"
                "BEGIN;\n"
                + "".join(
                    f"INSERT INTO t VALUES({i},{(i * 37) % 1000},'row_{i}');\n"
                    for i in range(nrows)
                )
                + "COMMIT;\n"
                "SELECT 'APP sqlite', COUNT(*), SUM(k) FROM t WHERE k > 250;\n"
            )

        targets.append(
            BenchTarget(
                name="sqlite",
                suite="apps",
                sources=sfiles,
                common_flags=[
                    f"-I{sdir}",
                    "-D_GNU_SOURCE",
                    "-DSQLITE_THREADSAFE=1",
                    "-DSQLITE_OMIT_LOAD_EXTENSION",
                ],
                cpu_std_flag="-std=c99",
                link_flags=["-lm", "-lpthread", "-ldl"],
                run_args_full=(":memory:",),
                run_args_quick=(":memory:",),
                stdin_full=_make_sql(10000),
                stdin_quick=_make_sql(1500),
            )
        )

    return targets


# ---------------------------------------------------------------------------
# Compilation, IR Stats, Linking, and Execution Engine
# ---------------------------------------------------------------------------

class OptQualityRunner:
    def __init__(
        self,
        gpucc_bin: str,
        gpucc_client_bin: str,
        daemon_sock: Optional[str],
        verify: bool,
        collect_ir_stats: bool,
        jobs: int,
        tmp_dir: Path,
    ):
        self.gpucc_bin = gpucc_bin
        self.gpucc_client_bin = gpucc_client_bin
        self.verify = verify
        self.collect_ir_stats = collect_ir_stats
        self.jobs = max(1, jobs)
        self.tmp_dir = tmp_dir
        self.daemon_sock = daemon_sock or f"/tmp/gpucc_opt_qual_{os.getpid()}.sock"
        self._daemon_active = False
        self._harness_obj_cache: Dict[str, str] = {}
        self._gpu_lock = threading.Lock()

    def resolve_bin(self, compiler: str) -> str:
        if compiler == "gpucc":
            return self.gpucc_bin
        if compiler == "gpucc-client":
            return self.gpucc_client_bin
        return shutil.which(compiler) or compiler

    def warmup_daemon(self) -> None:
        warm_c = self.tmp_dir / "_daemon_warmup.c"
        warm_o = self.tmp_dir / "_daemon_warmup.o"
        warm_c.write_text(
            "#include <stddef.h>\n#include <stdint.h>\n#include <stdio.h>\n"
            "#include <stdlib.h>\n#include <string.h>\n"
            "int gpucc_opt_bench_warmup(int x) { return x + 1; }\n",
            encoding="utf-8",
        )
        self._daemon_active = True
        cmd = [
            self.gpucc_client_bin,
            "--daemon-sock",
            self.daemon_sock,
            "-c",
            str(warm_c),
            "-o",
            str(warm_o),
        ]
        res = run_cmd(cmd, timeout_s=30.0)
        if res.returncode != 0:
            raise RuntimeError(
                f"Failed to start/warm gpucc daemon on {self.daemon_sock}: "
                f"{(res.stderr or res.stdout).strip()}"
            )

    def stop_daemon(self) -> None:
        if not self._daemon_active:
            return
        try:
            run_cmd(
                [self.gpucc_client_bin, "--daemon-stop", "--daemon-sock", self.daemon_sock],
                timeout_s=10.0,
            )
        finally:
            for suffix in ("", ".lock"):
                p = self.daemon_sock + suffix
                if os.path.exists(p):
                    try:
                        os.unlink(p)
                    except OSError:
                        pass
            self._daemon_active = False

    def _compile_once_to_objs(
        self,
        target: BenchTarget,
        mode: ModeSpec,
        out_dir: Path,
    ) -> Tuple[List[str], float]:
        shutil.rmtree(out_dir, ignore_errors=True)
        out_dir.mkdir(parents=True, exist_ok=True)
        comp_bin = self.resolve_bin(mode.compiler)

        if mode.is_gpu:
            cmd: List[str] = [comp_bin]
            if mode.compiler == "gpucc-client":
                self._daemon_active = True
                cmd += ["--daemon-sock", self.daemon_sock]
            if self.verify:
                cmd.append("--verify")
            cmd.append(mode.opt_flag)
            if len(target.sources) == 1:
                obj_path = str(out_dir / (Path(target.sources[0]).stem + ".o"))
                cmd += target.common_flags + ["-c", target.sources[0], "-o", obj_path]
                with self._gpu_lock:
                    res = run_cmd(cmd, timeout_s=180.0)
                if res.timed_out or res.returncode != 0 or not os.path.isfile(obj_path):
                    raise RuntimeError(
                        f"Compile failed [{target.name} / {mode.label}] (rc={res.returncode}): "
                        f"{(res.stderr or res.stdout)[-600:]}"
                    )
                return [obj_path], res.elapsed_ms
            else:
                cmd += ["--outdir", str(out_dir), "--batch-size", "128"] + target.common_flags + target.sources
                with self._gpu_lock:
                    res = run_cmd(cmd, timeout_s=180.0)
                if res.timed_out or res.returncode != 0:
                    raise RuntimeError(
                        f"Compile failed [{target.name} / {mode.label}] (rc={res.returncode}): "
                        f"{(res.stderr or res.stdout)[-600:]}"
                    )
                objs = sorted(str(p) for p in out_dir.glob("*.o"))
                if len(objs) < len(target.sources):
                    raise RuntimeError(
                        f"Compile incomplete [{target.name} / {mode.label}]: "
                        f"expected {len(target.sources)} .o files, got {len(objs)}"
                    )
                return objs, res.elapsed_ms

        # CPU compiler (gcc / clang)
        base_flags = [target.cpu_std_flag, mode.opt_flag, "-w"] + target.common_flags
        if len(target.sources) == 1:
            src = target.sources[0]
            obj_path = str(out_dir / (Path(src).stem + ".o"))
            res = run_cmd([comp_bin] + base_flags + ["-c", src, "-o", obj_path], timeout_s=180.0)
            if res.timed_out or res.returncode != 0 or not os.path.isfile(obj_path):
                raise RuntimeError(
                    f"Compile failed [{target.name} / {mode.label}] (rc={res.returncode}): "
                    f"{(res.stderr or res.stdout)[-600:]}"
                )
            return [obj_path], res.elapsed_ms

        t0 = time.perf_counter()
        workers = min(self.jobs, len(target.sources))
        objs_out: List[str] = []

        def _compile_cpu_item(idx_src: Tuple[int, str]) -> str:
            idx, src = idx_src
            obj_p = str(out_dir / f"{idx:04d}_{Path(src).stem}.o")
            r = run_cmd([comp_bin] + base_flags + ["-c", src, "-o", obj_p], timeout_s=240.0)
            if r.timed_out or r.returncode != 0 or not os.path.isfile(obj_p):
                raise RuntimeError(
                    f"Compile failed [{target.name} / {mode.label} / {os.path.basename(src)}] "
                    f"(rc={r.returncode}): {(r.stderr or r.stdout)[-500:]}"
                )
            return obj_p

        with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
            for fut in concurrent.futures.as_completed(
                [pool.submit(_compile_cpu_item, it) for it in enumerate(target.sources)]
            ):
                objs_out.append(fut.result())

        objs_out.sort()
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        return objs_out, elapsed_ms

    def collect_gpu_ir_counts(self, target: BenchTarget, mode: ModeSpec) -> Optional[Dict[str, int]]:
        if not self.collect_ir_stats or not mode.is_gpu:
            return None
        ir_dir = self.tmp_dir / f"ir_{target.name}_{mode.safe_tag}"
        shutil.rmtree(ir_dir, ignore_errors=True)
        ir_dir.mkdir(parents=True, exist_ok=True)
        try:
            comp_bin = self.resolve_bin(mode.compiler)
            cmd: List[str] = [comp_bin]
            if mode.compiler == "gpucc-client":
                self._daemon_active = True
                cmd += ["--daemon-sock", self.daemon_sock]
            cmd += [mode.opt_flag, "--dump-ir", "--outdir", str(ir_dir)] + target.common_flags + target.sources
            res = run_cmd(cmd, timeout_s=180.0)
            if res.timed_out or res.returncode != 0:
                return None
            total_ops = 0
            live_ops = 0
            nop_ops = 0
            for line in res.stdout.splitlines():
                m = IR_OP_RE.match(line)
                if m:
                    op = m.group(1)
                    total_ops += 1
                    if op == "IR_NOP":
                        nop_ops += 1
                    if op not in NON_LIVE_IR_OPS:
                        live_ops += 1
            return {
                "total_ir_ops": total_ops,
                "live_ir_ops": live_ops,
                "nop_ir_ops": nop_ops,
            }
        finally:
            shutil.rmtree(ir_dir, ignore_errors=True)

    def _get_harness_obj(self, target: BenchTarget) -> Optional[str]:
        if not target.harness_src:
            return None
        if target.name in self._harness_obj_cache:
            return self._harness_obj_cache[target.name]
        h_obj = str(self.tmp_dir / f"_harness_{target.name}.o")
        cmd = ["gcc", "-O2", "-std=c99", "-w"] + target.common_flags + ["-c", target.harness_src, "-o", h_obj]
        res = run_cmd(cmd, timeout_s=60.0)
        if res.timed_out or res.returncode != 0 or not os.path.isfile(h_obj):
            raise RuntimeError(f"Harness compile failed for {target.name}: {res.stderr}")
        self._harness_obj_cache[target.name] = h_obj
        return h_obj

    def benchmark_one(
        self,
        target: BenchTarget,
        mode: ModeSpec,
        repeats: int,
        quick: bool,
    ) -> Dict[str, Any]:
        work_dir = self.tmp_dir / f"work_{target.name}_{mode.safe_tag}"
        obj_dir = work_dir / "objs"
        exe_path = str(work_dir / f"{target.name}.exe")
        work_dir.mkdir(parents=True, exist_ok=True)

        try:
            # For multi-file apps in multi-repeat mode, compile once for CPU if huge?
            # No: measure exact compile repeats for micro, and for apps measure `compile_reps`
            # (1 compile repeat in --quick, `repeats` for micro and small apps; for sqlite CPU
            # cap compile repeats at 1 when quick else repeats so compile timings stay crisp).
            compile_times_ms: List[float] = []
            objs: List[str] = []
            for _ in range(repeats):
                objs, c_ms = self._compile_once_to_objs(target, mode, obj_dir)
                compile_times_ms.append(c_ms)

            text_bytes = sum_objs_text_bytes(objs)
            ir_stats = self.collect_gpu_ir_counts(target, mode)

            # Link executable once for runtime measurement
            link_inputs = list(objs)
            h_obj = self._get_harness_obj(target)
            if h_obj:
                link_inputs.append(h_obj)
            linker = "clang" if mode.compiler == "clang" else "gcc"
            lres = run_cmd([linker] + link_inputs + target.link_flags + ["-o", exe_path], timeout_s=120.0)
            if lres.timed_out or lres.returncode != 0 or not os.path.isfile(exe_path):
                raise RuntimeError(
                    f"Link failed [{target.name} / {mode.label}] (rc={lres.returncode}): "
                    f"{(lres.stderr or lres.stdout)[-600:]}"
                )

            run_args = list(target.run_args_quick if quick else target.run_args_full)
            run_stdin = target.stdin_quick if quick else target.stdin_full

            run_times_ms: List[float] = []
            outputs: List[str] = []
            for _ in range(repeats):
                rres = run_cmd([exe_path] + run_args, timeout_s=120.0, input_str=run_stdin)
                if rres.timed_out or rres.returncode != 0:
                    raise RuntimeError(
                        f"Runtime failure [{target.name} / {mode.label}] (rc={rres.returncode}, "
                        f"timeout={rres.timed_out}): {(rres.stderr or rres.stdout)[-600:]}"
                    )
                run_times_ms.append(rres.elapsed_ms)
                outputs.append(rres.stdout.strip())

            if len(set(outputs)) != 1:
                raise RuntimeError(
                    f"Non-deterministic output across repeats for [{target.name} / {mode.label}]: {outputs}"
                )

            output_sig = outputs[0]
            csum_match = re.search(r"checksum=(0x[0-9a-fA-F]+)", output_sig)
            checksum = csum_match.group(1).lower() if csum_match else output_sig

            rec: Dict[str, Any] = {
                "status": "OK",
                "output": output_sig,
                "checksum": checksum,
                "compile_best_ms": round(min(compile_times_ms), 3),
                "compile_median_ms": round(statistics.median(compile_times_ms), 3),
                "compile_runs_ms": [round(x, 3) for x in compile_times_ms],
                "text_bytes": text_bytes,
                "runtime_best_ms": round(min(run_times_ms), 3),
                "runtime_median_ms": round(statistics.median(run_times_ms), 3),
                "runtime_runs_ms": [round(x, 3) for x in run_times_ms],
            }
            if ir_stats is not None:
                rec.update(ir_stats)
            return rec
        finally:
            shutil.rmtree(work_dir, ignore_errors=True)


# ---------------------------------------------------------------------------
# Aggregations, Geometric Means, Ratios, & Baseline Diff Reporting
# ---------------------------------------------------------------------------

def geomean(vals: Sequence[float]) -> Optional[float]:
    clean = [max(v, 1e-6) for v in vals if v is not None and v > 0.0]
    if not clean:
        return None
    return math.exp(sum(math.log(v) for v in clean) / len(clean))


def pick_reference_mode(modes: Sequence[ModeSpec], preferred: Sequence[str]) -> Optional[str]:
    labels = [m.label for m in modes]
    for p in preferred:
        if p in labels:
            return p
    return None


def enrich_ratios(
    results_by_bench: Dict[str, Dict[str, Dict[str, Any]]],
    modes: Sequence[ModeSpec],
) -> Tuple[Optional[str], Optional[str]]:
    gpu_o0_ref = pick_reference_mode(modes, ("gpucc:-O0", "gpucc-client:-O0"))
    gcc_o2_ref = pick_reference_mode(modes, ("gcc:-O2", "clang:-O2", "gcc:-O3", "clang:-O3"))

    for bname, mdict in results_by_bench.items():
        t_gpu0 = mdict[gpu_o0_ref]["runtime_median_ms"] if (gpu_o0_ref and gpu_o0_ref in mdict) else None
        t_gcc2 = mdict[gcc_o2_ref]["runtime_median_ms"] if (gcc_o2_ref and gcc_o2_ref in mdict) else None
        sz_gcc2 = mdict[gcc_o2_ref]["text_bytes"] if (gcc_o2_ref and gcc_o2_ref in mdict) else None

        for m in modes:
            rec = mdict.get(m.label)
            if not rec:
                continue
            tm = max(rec["runtime_median_ms"], 1e-6)
            rec["speedup_vs_gpu_o0"] = round(t_gpu0 / tm, 4) if (t_gpu0 and t_gpu0 > 0) else None
            rec["speed_ratio_vs_gcc_o2"] = round(t_gcc2 / tm, 4) if (t_gcc2 and t_gcc2 > 0) else None
            rec["time_ratio_vs_gcc_o2"] = round(tm / max(t_gcc2, 1e-6), 4) if (t_gcc2 and t_gcc2 > 0) else None
            rec["size_ratio_vs_gcc_o2"] = (
                round(rec["text_bytes"] / sz_gcc2, 4) if (sz_gcc2 and sz_gcc2 > 0) else None
            )

    return gpu_o0_ref, gcc_o2_ref


def compute_summary(
    results_by_bench: Dict[str, Dict[str, Dict[str, Any]]],
    modes: Sequence[ModeSpec],
    collect_ir_stats: bool,
) -> Dict[str, Dict[str, Any]]:
    summary: Dict[str, Dict[str, Any]] = {}
    num_benches = len(results_by_bench)

    for m in modes:
        ml = m.label
        recs = [
            results_by_bench[b][ml]
            for b in results_by_bench
            if ml in results_by_bench[b] and results_by_bench[b][ml].get("status") == "OK"
        ]
        comp_best = [r["compile_best_ms"] for r in recs]
        comp_med = [r["compile_median_ms"] for r in recs]
        rt_best = [r["runtime_best_ms"] for r in recs]
        rt_med = [r["runtime_median_ms"] for r in recs]
        sizes = [float(r["text_bytes"]) for r in recs]
        sp_gpu0 = [r["speedup_vs_gpu_o0"] for r in recs if r.get("speedup_vs_gpu_o0") is not None]
        sp_gcc2 = [r["speed_ratio_vs_gcc_o2"] for r in recs if r.get("speed_ratio_vs_gcc_o2") is not None]
        tr_gcc2 = [r["time_ratio_vs_gcc_o2"] for r in recs if r.get("time_ratio_vs_gcc_o2") is not None]
        sz_gcc2 = [r["size_ratio_vs_gcc_o2"] for r in recs if r.get("size_ratio_vs_gcc_o2") is not None]

        srec: Dict[str, Any] = {
            "passed": len(recs),
            "total": num_benches,
            "total_compile_median_ms": round(sum(comp_med), 3),
            "geomean_compile_best_ms": round(geomean(comp_best) or 0.0, 3),
            "geomean_compile_median_ms": round(geomean(comp_med) or 0.0, 3),
            "total_text_bytes": int(sum(sizes)),
            "geomean_text_bytes": round(geomean(sizes) or 0.0, 1),
            "total_runtime_median_ms": round(sum(rt_med), 3),
            "geomean_runtime_best_ms": round(geomean(rt_best) or 0.0, 3),
            "geomean_runtime_median_ms": round(geomean(rt_med) or 0.0, 3),
            "geomean_speedup_vs_gpu_o0": round(geomean(sp_gpu0), 4) if sp_gpu0 else None,
            "geomean_speed_ratio_vs_gcc_o2": round(geomean(sp_gcc2), 4) if sp_gcc2 else None,
            "geomean_time_ratio_vs_gcc_o2": round(geomean(tr_gcc2), 4) if tr_gcc2 else None,
            "geomean_size_ratio_vs_gcc_o2": round(geomean(sz_gcc2), 4) if sz_gcc2 else None,
        }
        if collect_ir_stats:
            live_ir = [float(r["live_ir_ops"]) for r in recs if "live_ir_ops" in r]
            tot_ir = [float(r["total_ir_ops"]) for r in recs if "total_ir_ops" in r]
            if live_ir:
                srec["total_live_ir_ops"] = int(sum(live_ir))
                srec["geomean_live_ir_ops"] = round(geomean(live_ir) or 0.0, 1)
                srec["total_ir_ops"] = int(sum(tot_ir))
        summary[ml] = srec
    return summary


def print_summary_table(
    summary: Dict[str, Dict[str, Any]],
    modes: Sequence[ModeSpec],
    gpu_o0_ref: Optional[str],
    gcc_o2_ref: Optional[str],
    collect_ir_stats: bool,
) -> None:
    gpu_hdr = f"Spdup/{gpu_o0_ref}" if gpu_o0_ref else "Spdup/gpu-O0"
    gcc_hdr = f"Parity/{gcc_o2_ref}" if gcc_o2_ref else "Parity/gcc-O2"
    tgcc_hdr = f"Time/{gcc_o2_ref}" if gcc_o2_ref else "Time/gcc-O2"
    w_gpu = max(14, len(gpu_hdr))
    w_gcc = max(14, len(gcc_hdr))
    w_tgcc = max(12, len(tgcc_hdr))
    line_w = 96 + w_gpu + w_gcc + w_tgcc + (16 if collect_ir_stats else 0)

    print("\n" + "=" * line_w)
    print("GEOMETRIC-MEAN SUMMARY ACROSS ALL BENCHMARKS")
    print(
        "  Legend: Spdup = T(gpu-O0)/T(mode) [higher=faster] | "
        "Parity = T(gcc-O2)/T(mode) [1.00x=parity, higher=faster] | "
        "Time/gcc-O2 = T(mode)/T(gcc-O2) [1.00x=parity, lower=faster]"
    )
    print("=" * line_w)
    ir_col = f" | {'Live IR (tot)':>13}" if collect_ir_stats else ""
    print(
        f"{'Mode':<17} | {'Pass':>5} | {'Comp GM ms':>10} | {'Comp Tot ms':>11} | "
        f"{'.text Tot B':>11}{ir_col} | {'Run GM ms':>9} | "
        f"{gpu_hdr:>{w_gpu}} | {gcc_hdr:>{w_gcc}} | {tgcc_hdr:>{w_tgcc}}"
    )
    print("-" * line_w)
    for m in modes:
        s = summary[m.label]
        sp0 = f"{s['geomean_speedup_vs_gpu_o0']:.3f}x" if s["geomean_speedup_vs_gpu_o0"] is not None else "N/A"
        sp2 = f"{s['geomean_speed_ratio_vs_gcc_o2']:.3f}x" if s["geomean_speed_ratio_vs_gcc_o2"] is not None else "N/A"
        tr2 = f"{s['geomean_time_ratio_vs_gcc_o2']:.3f}x" if s["geomean_time_ratio_vs_gcc_o2"] is not None else "N/A"
        ir_str = ""
        if collect_ir_stats:
            if "total_live_ir_ops" in s:
                ir_str = f" | {s['total_live_ir_ops']:>13d}"
            else:
                ir_str = f" | {'-':>13}"
        print(
            f"{m.label:<17} | {s['passed']:>2d}/{s['total']:<2d} | "
            f"{s['geomean_compile_median_ms']:>10.2f} | {s['total_compile_median_ms']:>11.2f} | "
            f"{s['total_text_bytes']:>11d}{ir_str} | {s['geomean_runtime_median_ms']:>9.2f} | "
            f"{sp0:>{w_gpu}} | {sp2:>{w_gcc}} | {tr2:>{w_tgcc}}"
        )
    print("=" * line_w)


def compare_with_baseline(
    curr_payload: Dict[str, Any],
    baseline_path: str,
) -> Dict[str, Any]:
    with open(baseline_path, "r", encoding="utf-8") as f:
        base_payload = json.load(f)

    base_benches = base_payload.get("benchmarks", {})
    curr_benches = curr_payload.get("benchmarks", {})
    common_benches = [b for b in curr_benches if b in base_benches]
    diffs: Dict[str, Any] = {}

    print("\n" + "=" * 108)
    print(f"BASELINE COMPARISON vs {baseline_path} ({len(common_benches)} common benchmark(s))")
    print("  (+% Runtime Speedup = faster generated code | -% .text Delta = smaller code | -% Compile Delta = faster compile)")
    print("=" * 108)
    print(
        f"{'Mode':<17} | {'Runtime Speedup':>18} | {'.text Size Delta':>17} | "
        f"{'Compile-Time Delta':>19} | {'Live IR Delta':>14}"
    )
    print("-" * 108)

    curr_modes = curr_payload.get("meta", {}).get("modes", list(curr_payload.get("summary", {}).keys()))
    for mode_label in curr_modes:
        b_rt_list, c_rt_list = [], []
        b_cp_list, c_cp_list = [], []
        b_sz_tot, c_sz_tot = 0, 0
        b_ir_tot, c_ir_tot = 0, 0
        has_ir = True

        for bname in common_benches:
            br = base_benches[bname].get(mode_label)
            cr = curr_benches[bname].get(mode_label)
            if not br or not cr or br.get("status") != "OK" or cr.get("status") != "OK":
                continue
            b_rt_list.append(float(br["runtime_median_ms"]))
            c_rt_list.append(float(cr["runtime_median_ms"]))
            b_cp_list.append(float(br["compile_median_ms"]))
            c_cp_list.append(float(cr["compile_median_ms"]))
            b_sz_tot += int(br["text_bytes"])
            c_sz_tot += int(cr["text_bytes"])
            if "live_ir_ops" in br and "live_ir_ops" in cr:
                b_ir_tot += int(br["live_ir_ops"])
                c_ir_tot += int(cr["live_ir_ops"])
            else:
                has_ir = False

        if not c_rt_list:
            continue

        b_rt = max(geomean(b_rt_list) or 1e-6, 1e-6)
        c_rt = max(geomean(c_rt_list) or 1e-6, 1e-6)
        rt_speedup_pct = ((b_rt - c_rt) / b_rt) * 100.0
        rt_mult = b_rt / c_rt

        sz_delta_pct = ((c_sz_tot - b_sz_tot) / max(b_sz_tot, 1)) * 100.0

        b_cp = max(geomean(b_cp_list) or 1e-6, 1e-6)
        c_cp = geomean(c_cp_list) or 0.0
        cp_delta_pct = ((c_cp - b_cp) / b_cp) * 100.0

        ir_delta_pct: Optional[float] = None
        ir_str = "N/A"
        if has_ir and b_ir_tot > 0:
            ir_delta_pct = ((c_ir_tot - b_ir_tot) / b_ir_tot) * 100.0
            ir_str = f"{ir_delta_pct:+.2f}%"

        diffs[mode_label] = {
            "common_benchmarks": len(c_rt_list),
            "runtime_speedup_pct": round(rt_speedup_pct, 3),
            "runtime_speedup_x": round(rt_mult, 4),
            "text_size_delta_pct": round(sz_delta_pct, 3),
            "compile_time_delta_pct": round(cp_delta_pct, 3),
            "live_ir_delta_pct": round(ir_delta_pct, 3) if ir_delta_pct is not None else None,
        }
        print(
            f"{mode_label:<17} | {rt_speedup_pct:>+8.2f}% ({rt_mult:>5.2f}x) | "
            f"{sz_delta_pct:>+16.2f}% | {cp_delta_pct:>+18.2f}% | {ir_str:>14}"
        )
    print("=" * 108)
    return diffs


# ---------------------------------------------------------------------------
# CLI Entry Point
# ---------------------------------------------------------------------------

def build_arg_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description="4-Dimensional Optimization Quality & Compile-Speed Benchmark Suite for gpucc."
    )
    p.add_argument(
        "--suite",
        choices=("micro", "apps", "all"),
        default="micro",
        help="Benchmark suite to run: micro (16 compute kernels), apps (5 C99 codebases), or all (default: micro)",
    )
    p.add_argument(
        "--modes",
        default=DEFAULT_MODES,
        help=f"Comma-separated compiler:opt modes (default: {DEFAULT_MODES})",
    )
    p.add_argument(
        "--filter",
        default="",
        help="Case-insensitive substring filter on benchmark names",
    )
    p.add_argument(
        "--repeats",
        type=int,
        default=None,
        help="Number of compile & execution repeats (default: 3, or 1 when --quick is active)",
    )
    p.add_argument(
        "--quick",
        action="store_true",
        help="Fast smoke-verification scale (< 8 s for micro) with smaller inputs and 1 repeat by default",
    )
    p.add_argument(
        "--verify",
        action="store_true",
        help="Pass --verify (frontend brace + IR + ELF64 verification) to gpucc / gpucc-client",
    )
    p.add_argument(
        "--collect-ir-stats",
        action="store_true",
        help="Collect total & live micro-op IR counts via gpucc --dump-ir on gpucc* modes",
    )
    p.add_argument(
        "--daemon-sock",
        default=None,
        help="Private Unix domain socket path for gpucc-client modes (always stopped in finally:)",
    )
    p.add_argument(
        "--baseline-json",
        default=None,
        help="Compare against a previously saved JSON report and print %% deltas",
    )
    p.add_argument(
        "--json-out",
        default=None,
        help="Write complete 4-dimensional metrics report to JSON path",
    )
    p.add_argument(
        "--gpucc-bin",
        default=os.environ.get(
            "GPUCC_BIN",
            str(REPO_ROOT / "build" / "gpucc")
            if (REPO_ROOT / "build" / "gpucc").is_file()
            else str(MAIN_ROOT / "build" / "gpucc"),
        ),
        help="Path to gpucc binary",
    )
    p.add_argument(
        "--gpucc-client-bin",
        default=os.environ.get(
            "GPUCC_CLIENT_BIN",
            str(REPO_ROOT / "build" / "gpucc-client")
            if (REPO_ROOT / "build" / "gpucc-client").is_file()
            else str(MAIN_ROOT / "build" / "gpucc-client"),
        ),
        help="Path to gpucc-client binary",
    )
    p.add_argument(
        "--benchmarks-dir",
        default=os.environ.get(
            "GPUCC_BENCHMARKS_DIR",
            str(REPO_ROOT / "benchmarks")
            if (REPO_ROOT / "benchmarks").is_dir()
            else str(MAIN_ROOT / "benchmarks"),
        ),
        help="Path to upstream real-world benchmarks/ directory",
    )
    p.add_argument(
        "--jobs",
        type=int,
        default=min(16, os.cpu_count() or 8),
        help="Worker threads for multi-file CPU compiler modes in --suite apps",
    )
    return p


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = build_arg_parser().parse_args(argv)
    modes = parse_modes(args.modes)
    repeats = args.repeats if args.repeats is not None else (1 if args.quick else 3)
    if repeats < 1:
        raise ValueError("--repeats must be >= 1")

    tmp_dir = Path(f"/tmp/gpucc_opt_quality_{os.getpid()}")
    shutil.rmtree(tmp_dir, ignore_errors=True)
    tmp_dir.mkdir(parents=True, exist_ok=True)

    runner = OptQualityRunner(
        gpucc_bin=args.gpucc_bin,
        gpucc_client_bin=args.gpucc_client_bin,
        daemon_sock=args.daemon_sock,
        verify=args.verify,
        collect_ir_stats=args.collect_ir_stats,
        jobs=args.jobs,
        tmp_dir=tmp_dir,
    )

    t_suite_start = time.perf_counter()
    try:
        targets: List[BenchTarget] = []
        if args.suite in ("micro", "all"):
            targets.extend(discover_micro_targets(REPO_ROOT))
        if args.suite in ("apps", "all"):
            targets.extend(discover_app_targets(Path(args.benchmarks_dir), tmp_dir, quick=args.quick))

        if args.filter:
            needle = args.filter.lower()
            targets = [t for t in targets if needle in t.name.lower()]

        if not targets:
            print(f"ERROR: No benchmarks matched --suite={args.suite} --filter={args.filter!r}", file=sys.stderr)
            return 2

        if any(m.compiler == "gpucc-client" for m in modes):
            runner.warmup_daemon()

        golden_pref = (
            "gcc:-O0",
            "gcc:-O2",
            "clang:-O0",
            "clang:-O2",
            "gcc:-O1",
            "gcc:-O3",
            "clang:-O1",
            "clang:-O3",
        )
        golden_mode = pick_reference_mode(modes, golden_pref) or modes[0].label

        print(
            f"=== gpucc 4D Optimization Quality Suite | suite={args.suite} | "
            f"targets={len(targets)} | modes={len(modes)} | repeats={repeats} | "
            f"quick={args.quick} | verify={args.verify} | golden={golden_mode} ===",
            flush=True,
        )

        results_by_bench: Dict[str, Dict[str, Dict[str, Any]]] = {}

        def _eval_target(target: BenchTarget) -> Dict[str, Dict[str, Any]]:
            b_res: Dict[str, Dict[str, Any]] = {}
            if args.quick and target.suite == "micro" and len(modes) > 1:
                # Run CPU modes in parallel during --quick smoke checks while keeping GPU calls serialized
                gpu_modes = [m for m in modes if m.is_gpu]
                cpu_modes = [m for m in modes if not m.is_gpu]
                with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, len(cpu_modes))) as cpool:
                    cpu_futs = {
                        m.label: cpool.submit(runner.benchmark_one, target, m, repeats, args.quick)
                        for m in cpu_modes
                    }
                    for m in gpu_modes:
                        b_res[m.label] = runner.benchmark_one(target, m, repeats=repeats, quick=args.quick)
                    for ml, fut in cpu_futs.items():
                        b_res[ml] = fut.result()
            else:
                for m in modes:
                    b_res[m.label] = runner.benchmark_one(target, m, repeats=repeats, quick=args.quick)
            return b_res

        precomputed: Dict[str, Dict[str, Dict[str, Any]]] = {}
        micro_targets = [t for t in targets if t.suite == "micro"]
        if args.quick and len(micro_targets) > 1:
            # Parallelize across up to 4 microbenchmarks in --quick smoke mode for < 5s turnaround
            with concurrent.futures.ThreadPoolExecutor(max_workers=min(4, len(micro_targets))) as tpool:
                fmap = {t.name: tpool.submit(_eval_target, t) for t in micro_targets}
                for tname, fut in fmap.items():
                    precomputed[tname] = fut.result()

        for idx, target in enumerate(targets, 1):
            print(f"\n[{idx:02d}/{len(targets):02d}] {target.name} ({target.suite})", flush=True)
            b_res = precomputed[target.name] if target.name in precomputed else _eval_target(target)

            # Immediate golden checksum / deterministic stdout verification!
            golden_out = b_res[golden_mode]["output"]
            golden_csum = b_res[golden_mode]["checksum"]
            for m in modes:
                rec = b_res[m.label]
                if rec["output"] != golden_out:
                    print(
                        f"  [CHECKSUM/OUTPUT MISMATCH] {target.name} mode={m.label} vs golden={golden_mode}!\n"
                        f"    expected ({golden_mode}): {golden_out!r}\n"
                        f"    actual   ({m.label}): {rec['output']!r}",
                        file=sys.stderr,
                        flush=True,
                    )
                    return 1

            results_by_bench[target.name] = b_res

            # Print concise per-benchmark row per mode
            t_gpu0 = None
            for cand in ("gpucc:-O0", "gpucc-client:-O0"):
                if cand in b_res:
                    t_gpu0 = b_res[cand]["runtime_median_ms"]
                    break
            t_gcc2 = None
            for cand in ("gcc:-O2", "clang:-O2", "gcc:-O3"):
                if cand in b_res:
                    t_gcc2 = b_res[cand]["runtime_median_ms"]
                    break

            for m in modes:
                rec = b_res[m.label]
                sp0 = (
                    f"sp0={t_gpu0 / max(rec['runtime_median_ms'], 1e-6):5.2f}x"
                    if t_gpu0
                    else "sp0=  N/A "
                )
                rg2 = (
                    f"vs_gcc2={t_gcc2 / max(rec['runtime_median_ms'], 1e-6):5.2f}x"
                    if t_gcc2
                    else "vs_gcc2=  N/A "
                )
                ir_info = f" | live_ir={rec['live_ir_ops']:>6d}" if "live_ir_ops" in rec else ""
                print(
                    f"  {m.label:<16} | OK | comp={rec['compile_best_ms']:>7.2f}/{rec['compile_median_ms']:<7.2f}ms "
                    f"| .text={rec['text_bytes']:>8d}B{ir_info} "
                    f"| run={rec['runtime_best_ms']:>7.2f}/{rec['runtime_median_ms']:<7.2f}ms "
                    f"| {sp0} | {rg2} | {golden_csum[:22]}",
                    flush=True,
                )

        gpu_o0_ref, gcc_o2_ref = enrich_ratios(results_by_bench, modes)
        summary = compute_summary(results_by_bench, modes, collect_ir_stats=args.collect_ir_stats)
        print_summary_table(summary, modes, gpu_o0_ref, gcc_o2_ref, collect_ir_stats=args.collect_ir_stats)

        wall_s = round(time.perf_counter() - t_suite_start, 3)
        payload: Dict[str, Any] = {
            "meta": {
                "suite": args.suite,
                "modes": [m.label for m in modes],
                "golden_mode": golden_mode,
                "gpu_o0_reference": gpu_o0_ref,
                "gcc_o2_reference": gcc_o2_ref,
                "repeats": repeats,
                "quick": args.quick,
                "verify": args.verify,
                "collect_ir_stats": args.collect_ir_stats,
                "wall_time_s": wall_s,
                "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            },
            "summary": summary,
            "benchmarks": results_by_bench,
        }

        if args.baseline_json:
            payload["baseline_diff"] = compare_with_baseline(payload, args.baseline_json)

        if args.json_out:
            out_p = Path(args.json_out)
            out_p.parent.mkdir(parents=True, exist_ok=True)
            out_p.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
            print(f"\nSaved JSON benchmark report -> {out_p} (total wall time: {wall_s:.2f}s)", flush=True)
        else:
            print(f"\nCompleted 100% checksum-verified run in {wall_s:.2f}s.", flush=True)

        return 0
    finally:
        runner.stop_daemon()
        shutil.rmtree(tmp_dir, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
