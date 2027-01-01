#!/usr/bin/env python3
"""
Function-Level PC-Sampling & x86-64 Codegen-Gap Autopsy Profiler for gpucc.

Automatically answers three questions on any C program or multi-file real-world app:
  1. WHICH exact C functions account for the CPU runtime gap between a candidate
     compiler (default: gpucc-client:-O3) and reference (default: gcc:-O3), using
     zero-dependency POSIX ITIMER_PROF/SIGPROF statistical PC sampling (no `perf` needed).
  2. WHY the candidate's generated x86-64 machine code is slower in each hot function,
     via automated ELF .symtab + `objdump -d` static & structural disassembly autopsy.
  3. WHAT optimization pass / codegen transformation has the highest quantitative ROI
     across the entire corpus, ranked by estimated saveable CPU milliseconds.

Pure Python 3.12 stdlib + scripts/prof_pc_sampler.c (auto-compiled via gcc).
"""

from __future__ import annotations

import argparse
import bisect
import collections
import concurrent.futures
import json
import math
import os
import re
import shlex
import shutil
import signal
import statistics
import struct
import subprocess
import sys
import threading
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Counter, Dict, List, Optional, Sequence, Tuple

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
        except (ProcessLookupError, PermissionError):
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
# Auto-Build LD_PRELOAD Statistical PC Sampler
# ---------------------------------------------------------------------------

def ensure_sampler_so(explicit_path: Optional[str] = None) -> str:
    src_path = SCRIPT_DIR / "prof_pc_sampler.c"
    if not src_path.is_file():
        src_path = MAIN_ROOT / "scripts" / "prof_pc_sampler.c"
    if not src_path.is_file():
        raise FileNotFoundError(f"Cannot locate prof_pc_sampler.c near {SCRIPT_DIR}")

    if explicit_path:
        so_path = Path(explicit_path)
    else:
        so_path = Path(f"/tmp/libgpucc_pcsample_{os.getuid()}.so")

    need_build = True
    if so_path.is_file():
        try:
            if so_path.stat().st_mtime >= src_path.stat().st_mtime:
                need_build = False
        except OSError:
            need_build = True

    if need_build:
        so_path.parent.mkdir(parents=True, exist_ok=True)
        tmp_so = str(so_path) + f".tmp.{os.getpid()}"
        cmd = [
            "gcc",
            "-O2",
            "-Wall",
            "-Wextra",
            "-shared",
            "-fPIC",
            str(src_path),
            "-ldl",
            "-o",
            tmp_so,
        ]
        res = run_cmd(cmd, timeout_s=30.0)
        if res.returncode != 0 or not os.path.isfile(tmp_so):
            raise RuntimeError(
                f"Failed to compile {src_path} -> {so_path} (rc={res.returncode}):\n{res.stderr}"
            )
        os.replace(tmp_so, so_path)
    return str(so_path)


# ---------------------------------------------------------------------------
# Compiler Mode Representation
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class ModeSpec:
    label: str       # e.g. "gpucc-client:-O3"
    compiler: str    # "gpucc" | "gpucc-client" | "gcc" | "clang"
    opt_flag: str    # "-O0" | "-O1" | "-O2" | "-O3" | "-Os"

    @property
    def is_gpu(self) -> bool:
        return self.compiler in ("gpucc", "gpucc-client")

    @property
    def safe_tag(self) -> str:
        return re.sub(r"[^A-Za-z0-9_.-]+", "_", self.label)


def parse_mode(spec: str) -> ModeSpec:
    tok = spec.strip()
    if ":" in tok:
        comp, opt = tok.split(":", 1)
    elif "_" in tok:
        comp, opt = tok.split("_", 1)
    else:
        comp, opt = tok, "-O3"
    comp = comp.strip()
    opt = opt.strip()
    if comp not in ("gpucc", "gpucc-client", "gcc", "clang"):
        raise ValueError(
            f"Unsupported compiler '{comp}' in '{spec}' (expected gpucc, gpucc-client, gcc, or clang)"
        )
    if not opt.startswith("-O"):
        raise ValueError(f"Invalid opt flag '{opt}' in '{spec}' (expected -O0/-O1/-O2/-O3/-Os)")
    return ModeSpec(label=f"{comp}:{opt}", compiler=comp, opt_flag=opt)


# ---------------------------------------------------------------------------
# Target Discovery (Micro, Apps, Custom Sources, Prebuilt Bin-Pairs, Manifest)
# ---------------------------------------------------------------------------

@dataclass
class ProfileTarget:
    name: str
    suite: str                 # "micro" | "apps" | "sources" | "binpair"
    sources: List[str] = field(default_factory=list)
    common_flags: List[str] = field(default_factory=list)
    cpu_std_flag: str = "-std=c11"
    link_flags: List[str] = field(default_factory=list)
    harness_src: Optional[str] = None
    run_args: Tuple[str, ...] = ()
    stdin_data: Optional[str] = None
    cand_bin: Optional[str] = None
    ref_bin: Optional[str] = None
    strict_output_match: bool = True


def discover_micro_targets(repo_root: Path, quick: bool) -> List[ProfileTarget]:
    bench_dir = repo_root / "tests" / "opt_benchmarks"
    if not bench_dir.is_dir():
        bench_dir = MAIN_ROOT / "tests" / "opt_benchmarks"
    targets: List[ProfileTarget] = []
    for cf in sorted(bench_dir.glob("*.c")):
        targets.append(
            ProfileTarget(
                name=cf.stem,
                suite="micro",
                sources=[str(cf)],
                common_flags=[],
                cpu_std_flag="-std=c11",
                link_flags=[],
                run_args=("16",) if quick else (),
                strict_output_match=True,
            )
        )
    return targets


def write_app_harnesses(tmp_dir: Path, quick: bool) -> Dict[str, str]:
    mb_z = 1 if quick else 4
    mb_sha = 4 if quick else 16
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


def discover_app_targets(bench_root: Path, tmp_dir: Path, quick: bool) -> List[ProfileTarget]:
    if not bench_root.is_dir():
        raise FileNotFoundError(
            f"Benchmarks directory not found at {bench_root}. Run scripts/fetch_benchmarks.sh first."
        )
    harnesses = write_app_harnesses(tmp_dir, quick=quick)
    targets: List[ProfileTarget] = []

    zdir = bench_root / "zlib-1.3.1"
    if zdir.is_dir():
        zfiles = sorted(
            str(p) for p in zdir.glob("*.c") if p.name not in ("example.c", "minigzip.c")
        )
        targets.append(
            ProfileTarget(
                name="zlib",
                suite="apps",
                sources=zfiles,
                common_flags=[f"-I{zdir}", "-DHAVE_UNISTD_H", "-D_LARGEFILE64_SOURCE=1"],
                cpu_std_flag="-std=c99",
                link_flags=[],
                harness_src=harnesses["zlib"],
            )
        )

    ldir = bench_root / "lua-5.4.7" / "src"
    if ldir.is_dir():
        lfiles = sorted(str(p) for p in ldir.glob("*.c") if p.name != "luac.c")
        fib_n = 27 if quick else 31
        lua_expr = (
            f"local function fib(n) if n<2 then return n end return fib(n-1)+fib(n-2) end "
            f"print('APP lua fib{fib_n}=' .. tostring(fib({fib_n})) .. ' OK')"
        )
        targets.append(
            ProfileTarget(
                name="lua",
                suite="apps",
                sources=lfiles,
                common_flags=[f"-I{ldir}", "-DLUA_USE_POSIX"],
                cpu_std_flag="-std=c99",
                link_flags=["-lm"],
                run_args=("-e", lua_expr),
            )
        )

    zsdir = bench_root / "zstd-1.5.6" / "lib"
    if zsdir.is_dir():
        zsfiles = sorted(str(p) for p in zsdir.rglob("*.c") if "/legacy/" not in str(p))
        targets.append(
            ProfileTarget(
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

    mdir = bench_root / "mbedtls-2.28.9"
    if (mdir / "library").is_dir():
        mfiles = sorted(str(p) for p in (mdir / "library").glob("*.c"))
        targets.append(
            ProfileTarget(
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

    sdir = bench_root / "sqlite-amalgamation-3470200"
    if sdir.is_dir():
        nrows = 2500 if quick else 10000
        sql = (
            "CREATE TABLE t(id INTEGER PRIMARY KEY, k INTEGER, v TEXT);\n"
            "BEGIN;\n"
            + "".join(f"INSERT INTO t VALUES({i},{(i * 37) % 1000},'row_{i}');\n" for i in range(nrows))
            + "COMMIT;\n"
            "SELECT 'APP sqlite', COUNT(*), SUM(k) FROM t WHERE k > 250;\n"
        )
        targets.append(
            ProfileTarget(
                name="sqlite",
                suite="apps",
                sources=[str(sdir / "sqlite3.c"), str(sdir / "shell.c")],
                common_flags=[
                    f"-I{sdir}",
                    "-D_GNU_SOURCE",
                    "-DSQLITE_THREADSAFE=1",
                    "-DSQLITE_OMIT_LOAD_EXTENSION",
                ],
                cpu_std_flag="-std=c99",
                link_flags=["-lm", "-lpthread", "-ldl"],
                run_args=(":memory:",),
                stdin_data=sql,
            )
        )

    return targets


def load_manifest_targets(manifest_path: str) -> List[ProfileTarget]:
    p = Path(manifest_path)
    raw = json.loads(p.read_text(encoding="utf-8"))
    items = raw.get("targets", raw) if isinstance(raw, dict) else raw
    if not isinstance(items, list):
        raise ValueError(f"Manifest {manifest_path} must be a JSON list or {{\"targets\": [...]}}")
    targets: List[ProfileTarget] = []
    for idx, entry in enumerate(items):
        name = str(entry.get("name", f"target_{idx}"))
        run_args = tuple(str(x) for x in entry.get("args", entry.get("run_args", [])))
        stdin_data = entry.get("stdin")
        if stdin_data is None and entry.get("stdin_file"):
            stdin_data = Path(entry["stdin_file"]).read_text(encoding="utf-8", errors="replace")
        if entry.get("cand_bin") and entry.get("ref_bin"):
            targets.append(
                ProfileTarget(
                    name=name,
                    suite="binpair",
                    run_args=run_args,
                    stdin_data=stdin_data,
                    cand_bin=str(entry["cand_bin"]),
                    ref_bin=str(entry["ref_bin"]),
                    strict_output_match=bool(entry.get("strict_output_match", False)),
                )
            )
        elif entry.get("sources"):
            targets.append(
                ProfileTarget(
                    name=name,
                    suite="sources",
                    sources=[str(s) for s in entry["sources"]],
                    common_flags=[str(f) for f in entry.get("cflags", entry.get("common_flags", []))],
                    cpu_std_flag=str(entry.get("cpu_std_flag", "-std=c11")),
                    link_flags=[str(f) for f in entry.get("ldflags", entry.get("link_flags", []))],
                    harness_src=entry.get("harness_src"),
                    run_args=run_args,
                    stdin_data=stdin_data,
                    strict_output_match=bool(entry.get("strict_output_match", True)),
                )
            )
        else:
            raise ValueError(f"Manifest entry '{name}' must provide either cand_bin+ref_bin or sources")
    return targets


# ---------------------------------------------------------------------------
# Compiler & Build Runner (Safe Private Daemon Management)
# ---------------------------------------------------------------------------

class BuildDriver:
    def __init__(
        self,
        gpucc_bin: str,
        gpucc_client_bin: str,
        daemon_sock: Optional[str],
        verify: bool,
        jobs: int,
        tmp_dir: Path,
    ):
        self.gpucc_bin = gpucc_bin
        self.gpucc_client_bin = gpucc_client_bin
        self.verify = verify
        self.jobs = max(1, jobs)
        self.tmp_dir = tmp_dir
        self.daemon_sock = daemon_sock or f"/tmp/gpucc_eval_gaps_{os.getpid()}.sock"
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
            "#include <stdint.h>\nint gpucc_gap_prof_warmup(int x) { return x + 1; }\n",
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

    def _get_harness_obj(self, target: ProfileTarget) -> Optional[str]:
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

    def build_target(self, target: ProfileTarget, mode: ModeSpec, work_dir: Path) -> str:
        obj_dir = work_dir / f"objs_{mode.safe_tag}"
        shutil.rmtree(obj_dir, ignore_errors=True)
        obj_dir.mkdir(parents=True, exist_ok=True)
        exe_path = str(work_dir / f"{target.name}_{mode.safe_tag}.exe")

        comp_bin = self.resolve_bin(mode.compiler)
        objs: List[str] = []

        if mode.is_gpu:
            cmd: List[str] = [comp_bin]
            if mode.compiler == "gpucc-client":
                self._daemon_active = True
                cmd += ["--daemon-sock", self.daemon_sock]
            if self.verify:
                cmd.append("--verify")
            cmd.append(mode.opt_flag)
            if len(target.sources) == 1:
                obj_p = str(obj_dir / (Path(target.sources[0]).stem + ".o"))
                cmd += target.common_flags + ["-c", target.sources[0], "-o", obj_p]
                with self._gpu_lock:
                    res = run_cmd(cmd, timeout_s=180.0)
                if res.timed_out or res.returncode != 0 or not os.path.isfile(obj_p):
                    raise RuntimeError(
                        f"Compile failed [{target.name} / {mode.label}] (rc={res.returncode}): "
                        f"{(res.stderr or res.stdout)[-600:]}"
                    )
                objs = [obj_p]
            else:
                cmd += ["--outdir", str(obj_dir), "--batch-size", "128"] + target.common_flags + target.sources
                with self._gpu_lock:
                    res = run_cmd(cmd, timeout_s=180.0)
                if res.timed_out or res.returncode != 0:
                    raise RuntimeError(
                        f"Compile failed [{target.name} / {mode.label}] (rc={res.returncode}): "
                        f"{(res.stderr or res.stdout)[-600:]}"
                    )
                objs = sorted(str(p) for p in obj_dir.glob("*.o"))
                if len(objs) < len(target.sources):
                    raise RuntimeError(
                        f"Compile incomplete [{target.name} / {mode.label}]: "
                        f"expected {len(target.sources)} .o files, got {len(objs)}"
                    )
        else:
            base_flags = [target.cpu_std_flag, mode.opt_flag, "-w"] + target.common_flags
            if len(target.sources) == 1:
                src = target.sources[0]
                obj_p = str(obj_dir / (Path(src).stem + ".o"))
                res = run_cmd([comp_bin] + base_flags + ["-c", src, "-o", obj_p], timeout_s=180.0)
                if res.timed_out or res.returncode != 0 or not os.path.isfile(obj_p):
                    raise RuntimeError(
                        f"Compile failed [{target.name} / {mode.label}] (rc={res.returncode}): "
                        f"{(res.stderr or res.stdout)[-600:]}"
                    )
                objs = [obj_p]
            else:
                workers = min(self.jobs, len(target.sources))

                def _compile_one(idx_src: Tuple[int, str]) -> str:
                    idx, src = idx_src
                    obj_p = str(obj_dir / f"{idx:04d}_{Path(src).stem}.o")
                    r = run_cmd([comp_bin] + base_flags + ["-c", src, "-o", obj_p], timeout_s=240.0)
                    if r.timed_out or r.returncode != 0 or not os.path.isfile(obj_p):
                        raise RuntimeError(
                            f"Compile failed [{target.name} / {mode.label} / {os.path.basename(src)}] "
                            f"(rc={r.returncode}): {(r.stderr or r.stdout)[-500:]}"
                        )
                    return obj_p

                with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
                    for fut in concurrent.futures.as_completed(
                        [pool.submit(_compile_one, it) for it in enumerate(target.sources)]
                    ):
                        objs.append(fut.result())
                objs.sort()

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
        return exe_path


# ---------------------------------------------------------------------------
# Pure-Python ELF64 Symbol Table & PLT Resolver (handles st_size == 0!)
# ---------------------------------------------------------------------------

CLONE_SUFFIX_RE = re.compile(
    r"(?:\.(?:isra|constprop|part|lto_priv|clone|avx2|avx|sse4|sse2|fma)\.\d+|\.cold(?:\.\d+)?)+$"
)
PLT_HDR_RE = re.compile(r"^([0-9a-fA-F]+)\s+<([^>]+)>:")


def canonical_func_name(name: str) -> str:
    if ":" in name:
        return name
    base = CLONE_SUFFIX_RE.sub("", name)
    return base if base else name


def short_lib_prefix(module_path: str) -> str:
    base = os.path.basename(module_path)
    if base.startswith("libc.so") or base.startswith("libc-"):
        return "libc"
    if base.startswith("libm.so") or base.startswith("libm-"):
        return "libm"
    if base.startswith("libpthread"):
        return "libpthread"
    if base.startswith("ld-linux"):
        return "ld.so"
    if ".so" in base:
        return base.split(".so", 1)[0]
    return base or "ext"


@dataclass(frozen=True)
class ElfFuncSym:
    name: str
    start: int
    end: int
    declared_size: int
    shndx: int
    is_plt: bool = False


class ElfSymbolResolver:
    def __init__(self, path: str, include_plt: bool = True):
        self.path = path
        self.symbols: List[ElfFuncSym] = []
        self._starts: List[int] = []
        self.by_name: Dict[str, List[ElfFuncSym]] = collections.defaultdict(list)
        self.by_canonical: Dict[str, List[ElfFuncSym]] = collections.defaultdict(list)
        self._parse(include_plt=include_plt)

    def _parse(self, include_plt: bool) -> None:
        if not self.path or not os.path.isfile(self.path):
            return
        try:
            with open(self.path, "rb") as f:
                data = f.read()
        except OSError:
            return
        if len(data) < 64 or data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
            return

        e_shoff, = struct.unpack_from("<Q", data, 40)
        e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 58)
        if e_shoff == 0 or e_shentsize < 64 or e_shoff + e_shentsize * e_shnum > len(data):
            return

        # Parse section headers
        sections: List[Tuple[int, int, int, int, int, int, int, int]] = []
        for i in range(e_shnum):
            off = e_shoff + i * e_shentsize
            sh_name, sh_type, sh_flags, sh_addr, sh_offset, sh_size, sh_link, _, _, sh_entsize = (
                struct.unpack_from("<IIQQQQIIQQ", data, off)
            )
            sections.append((sh_name, sh_type, sh_flags, sh_addr, sh_offset, sh_size, sh_link, sh_entsize))

        shstr = b""
        if 0 <= e_shstrndx < len(sections):
            _, _, _, _, shstr_off, shstr_sz, _, _ = sections[e_shstrndx]
            shstr = data[shstr_off : shstr_off + shstr_sz]

        def _cstr(buf: bytes, idx: int) -> str:
            if idx < 0 or idx >= len(buf):
                return ""
            end = buf.find(b"\x00", idx)
            if end < 0:
                end = len(buf)
            return buf[idx:end].decode("utf-8", errors="replace")

        SHF_EXECINSTR = 0x4
        SHT_SYMTAB = 2
        SHT_DYNSYM = 11
        SHT_NOBITS = 8

        exec_secs: Dict[int, Tuple[str, int, int]] = {}
        sym_tables: List[Tuple[int, int, int, int]] = []
        for idx, (sh_name, sh_type, sh_flags, sh_addr, sh_offset, sh_size, sh_link, sh_entsize) in enumerate(sections):
            sname = _cstr(shstr, sh_name)
            if (sh_flags & SHF_EXECINSTR) != 0 and sh_type != SHT_NOBITS and sh_size > 0:
                exec_secs[idx] = (sname, sh_addr, sh_addr + sh_size)
            if sh_type in (SHT_SYMTAB, SHT_DYNSYM) and sh_entsize >= 24:
                sym_tables.append((sh_type, sh_offset, sh_size, sh_link))

        # Prefer .symtab first, fall back to .dynsym (e.g. stripped libc.so.6)
        sym_tables.sort(key=lambda x: 0 if x[0] == SHT_SYMTAB else 1)

        # (shndx, addr) -> best (prio, name, declared_size)
        best_at_addr: Dict[Tuple[int, int], Tuple[Tuple[int, int, int], str, int]] = {}

        for st_tbl_type, sh_offset, sh_size, sh_link in sym_tables:
            if not (0 <= sh_link < len(sections)):
                continue
            _, _, _, _, str_off, str_sz, _, _ = sections[sh_link]
            strtab = data[str_off : str_off + str_sz]
            count = sh_size // 24
            for i in range(count):
                off = sh_offset + i * 24
                st_name, st_info, _st_other, st_shndx, st_value, st_size = struct.unpack_from("<IBBHQQ", data, off)
                if st_shndx not in exec_secs or st_value == 0:
                    continue
                st_type = st_info & 0xF
                st_bind = st_info >> 4
                if st_type not in (0, 2, 10):  # NOTYPE, FUNC, GNU_IFUNC
                    continue
                name = _cstr(strtab, st_name)
                if not name or name.startswith(".L") or name.startswith("$"):
                    continue
                if st_type == 0 and (name.endswith(".o") or name.startswith("__GNU")):
                    continue
                # Priority: FUNC/IFUNC > NOTYPE, .symtab > .dynsym, GLOBAL > LOCAL, non-zero size > 0, non-underscore
                prio = (
                    2 if st_type in (2, 10) else 0,
                    1 if st_tbl_type == SHT_SYMTAB else 0,
                    1 if st_size > 0 else 0,
                    1 if st_bind == 1 else 0,
                    0 if name.startswith("_") else 1,
                )
                key = (st_shndx, st_value)
                prev = best_at_addr.get(key)
                if prev is None or prio > prev[0]:
                    best_at_addr[key] = (prio, name, st_size)

        # Group by executable section and infer end address when st_size == 0 (crucial for gpucc!)
        by_sec: Dict[int, List[Tuple[int, str, int]]] = collections.defaultdict(list)
        for (shndx, addr), (_prio, name, decl_sz) in best_at_addr.items():
            by_sec[shndx].append((addr, name, decl_sz))

        raw_syms: List[ElfFuncSym] = []
        for shndx, items in by_sec.items():
            _sname, _sec_start, sec_end = exec_secs[shndx]
            items.sort(key=lambda x: x[0])
            for idx, (addr, name, decl_sz) in enumerate(items):
                next_addr = items[idx + 1][0] if idx + 1 < len(items) else sec_end
                if decl_sz > 0:
                    end_addr = min(addr + decl_sz, sec_end)
                    # Guard against overlapping/truncated symbols
                    if end_addr <= addr:
                        end_addr = next_addr
                else:
                    end_addr = next_addr
                if end_addr > addr:
                    raw_syms.append(ElfFuncSym(name=name, start=addr, end=end_addr, declared_size=decl_sz, shndx=shndx))

        # Also parse .plt / .plt.sec entries via objdump for clean @plt attribution
        if include_plt:
            plt_secs = [s for s in exec_secs.values() if s[0] in (".plt", ".plt.sec", ".plt.got")]
            if plt_secs:
                plt_syms = self._parse_plt_symbols(plt_secs)
                existing_starts = {s.start for s in raw_syms}
                for ps in plt_syms:
                    if ps.start not in existing_starts:
                        raw_syms.append(ps)

        raw_syms.sort(key=lambda s: (s.start, -s.end))
        self.symbols = raw_syms
        self._starts = [s.start for s in raw_syms]
        for s in raw_syms:
            self.by_name[s.name].append(s)
            self.by_canonical[canonical_func_name(s.name)].append(s)

    def _parse_plt_symbols(self, plt_secs: List[Tuple[str, int, int]]) -> List[ElfFuncSym]:
        sec_args: List[str] = []
        sec_ends: Dict[str, int] = {}
        for sname, _sstart, send in plt_secs:
            sec_args += ["-j", sname]
            sec_ends[sname] = send
        res = run_cmd(["objdump", "-d", "--no-show-raw-insn"] + sec_args + [self.path], timeout_s=15.0)
        if res.returncode != 0:
            return []
        entries: List[Tuple[int, str]] = []
        for line in res.stdout.splitlines():
            m = PLT_HDR_RE.match(line)
            if m:
                addr = int(m.group(1), 16)
                name = m.group(2)
                entries.append((addr, name))
        entries.sort(key=lambda x: x[0])
        max_plt_end = max(sec_ends.values())
        out: List[ElfFuncSym] = []
        for i, (addr, name) in enumerate(entries):
            end = entries[i + 1][0] if i + 1 < len(entries) else max_plt_end
            if end > addr:
                out.append(ElfFuncSym(name=name, start=addr, end=end, declared_size=end - addr, shndx=-1, is_plt=True))
        return out

    def lookup(self, vaddr: int) -> Optional[ElfFuncSym]:
        if not self._starts:
            return None
        idx = bisect.bisect_right(self._starts, vaddr) - 1
        if idx >= 0:
            sym = self.symbols[idx]
            if sym.start <= vaddr < sym.end:
                return sym
        return None


_ELF_CACHE: Dict[Tuple[str, bool], ElfSymbolResolver] = {}


def get_elf_resolver(path: str, include_plt: bool = True) -> ElfSymbolResolver:
    key = (path, include_plt)
    res = _ELF_CACHE.get(key)
    if res is None:
        res = ElfSymbolResolver(path, include_plt=include_plt)
        _ELF_CACHE[key] = res
    return res


# ---------------------------------------------------------------------------
# Statistical PC-Sampling Execution & Function Attribution
# ---------------------------------------------------------------------------

@dataclass
class BinaryProfile:
    binary_path: str
    runs: int
    median_cpu_ms: float
    total_cpu_ms: float
    median_wall_ms: float
    stdout_sig: str
    total_samples: int
    overflow_samples: int
    main_samples: int
    main_resolved_samples: int
    all_resolved_samples: int
    func_samples: Counter[str]                  # canonical_name -> sample count
    func_cpu_ms: Dict[str, float]               # canonical_name -> estimated single-run CPU ms
    vaddr_samples: Counter[int]                 # main-exe ELF vaddr -> sample count
    raw_sym_samples: Counter[str]               # raw ELF symbol name -> sample count

    @property
    def main_resolve_pct(self) -> float:
        return (100.0 * self.main_resolved_samples / self.main_samples) if self.main_samples > 0 else 100.0

    @property
    def all_resolve_pct(self) -> float:
        return (100.0 * self.all_resolved_samples / self.total_samples) if self.total_samples > 0 else 100.0


def profile_binary(
    binary_path: str,
    sampler_so: str,
    run_args: Sequence[str],
    stdin_data: Optional[str],
    tmp_dir: Path,
    tag: str,
    sample_usec: int,
    min_sample_ms: float,
    min_samples: int,
    max_runs: int,
) -> BinaryProfile:
    main_resolver = get_elf_resolver(binary_path, include_plt=True)
    cpu_ms_runs: List[float] = []
    wall_ms_runs: List[float] = []
    agg_func_samples: Counter[str] = collections.Counter()
    agg_raw_samples: Counter[str] = collections.Counter()
    agg_vaddr_samples: Counter[int] = collections.Counter()

    total_samples = 0
    overflow_samples = 0
    main_samples = 0
    main_resolved = 0
    all_resolved = 0
    total_cpu_ms = 0.0
    stdout_sig = ""

    env = os.environ.copy()
    existing_preload = env.get("LD_PRELOAD", "")
    env["LD_PRELOAD"] = f"{sampler_so}:{existing_preload}" if existing_preload else sampler_so
    env["GPUCC_PCSAMPLE_USEC"] = str(sample_usec)

    runs = 0
    while runs < max_runs:
        out_json = str(tmp_dir / f"pcsample_{tag}_{runs}.json")
        env["GPUCC_PCSAMPLE_OUT"] = out_json
        rres = run_cmd([binary_path] + list(run_args), timeout_s=120.0, env=env, input_str=stdin_data)
        if rres.timed_out or rres.returncode != 0:
            raise RuntimeError(
                f"Profiled execution failed for {binary_path} (rc={rres.returncode}, "
                f"timeout={rres.timed_out}): {(rres.stderr or rres.stdout)[-600:]}"
            )
        if runs == 0:
            stdout_sig = rres.stdout.strip()
        runs += 1

        if not os.path.isfile(out_json):
            raise RuntimeError(
                f"PC sampler did not emit {out_json} for {binary_path} "
                "(binary may have called _exit() or ignored LD_PRELOAD)"
            )
        payload = json.loads(Path(out_json).read_text(encoding="utf-8"))
        try:
            os.unlink(out_json)
        except OSError:
            pass

        run_cpu = float(payload.get("cpu_ms", rres.elapsed_ms))
        run_wall = float(payload.get("wall_ms", rres.elapsed_ms))
        cpu_ms_runs.append(run_cpu)
        wall_ms_runs.append(run_wall)
        total_cpu_ms += run_cpu
        total_samples += int(payload.get("total_samples", 0))
        overflow_samples += int(payload.get("overflow_samples", 0))

        for s in payload.get("samples", []):
            cnt = int(s["count"])
            vaddr = int(s["vaddr"], 16)
            is_main = bool(s.get("is_main", False))
            mod = str(s.get("module", ""))
            dlsym = str(s.get("dlsym", ""))

            if is_main:
                main_samples += cnt
                agg_vaddr_samples[vaddr] += cnt
                sym = main_resolver.lookup(vaddr)
                if sym is not None:
                    main_resolved += cnt
                    all_resolved += cnt
                    raw_name = sym.name
                    canon = canonical_func_name(raw_name)
                else:
                    raw_name = f"[main:0x{vaddr:x}]"
                    canon = raw_name
                agg_raw_samples[raw_name] += cnt
                agg_func_samples[canon] += cnt
            else:
                prefix = short_lib_prefix(mod)
                sym_name = ""
                if dlsym:
                    sym_name = dlsym
                elif mod and os.path.isfile(mod):
                    ext_res = get_elf_resolver(mod, include_plt=False)
                    esym = ext_res.lookup(vaddr)
                    if esym is not None:
                        sym_name = esym.name
                if sym_name:
                    all_resolved += cnt
                    label = f"{prefix}:{sym_name}"
                else:
                    # Group stripped internal libc/libm IFUNC bodies cleanly (e.g., glibc AVX2 memcpy/memset)
                    label = f"{prefix}:.text+0x{vaddr:x}"
                agg_raw_samples[label] += cnt
                agg_func_samples[label] += cnt

        # Stop once we have enough CPU time AND enough samples (and at least 2 runs if single run is short)
        if total_cpu_ms >= min_sample_ms and total_samples >= min_samples:
            if runs >= 2 or run_cpu >= min_sample_ms:
                break

    median_cpu = statistics.median(cpu_ms_runs) if cpu_ms_runs else 0.0
    median_wall = statistics.median(wall_ms_runs) if wall_ms_runs else 0.0

    # Attribute single-run median CPU ms proportionally across observed sample counts
    denom = max(sum(agg_func_samples.values()), 1)
    func_cpu_ms = {
        fn: median_cpu * (cnt / denom)
        for fn, cnt in agg_func_samples.items()
    }

    return BinaryProfile(
        binary_path=binary_path,
        runs=runs,
        median_cpu_ms=median_cpu,
        total_cpu_ms=total_cpu_ms,
        median_wall_ms=median_wall,
        stdout_sig=stdout_sig,
        total_samples=total_samples,
        overflow_samples=overflow_samples,
        main_samples=main_samples,
        main_resolved_samples=main_resolved,
        all_resolved_samples=all_resolved,
        func_samples=agg_func_samples,
        func_cpu_ms=func_cpu_ms,
        vaddr_samples=agg_vaddr_samples,
        raw_sym_samples=agg_raw_samples,
    )


# ---------------------------------------------------------------------------
# Static x86-64 Disassembly Autopsy Engine
# ---------------------------------------------------------------------------

INSN_LINE_RE = re.compile(r"^\s*([0-9a-fA-F]+):\s+(.+?)\s*$")
CALL_TARGET_RE = re.compile(r"<([^>+]+)(?:\+0x[0-9a-fA-F]+)?>")
JUMP_ADDR_RE = re.compile(r"^([0-9a-fA-F]+)\b")

X86_PREFIXES = frozenset({
    "rep", "repz", "repe", "repnz", "repne", "lock", "data16", "data32",
    "addr32", "cs", "ds", "es", "fs", "gs", "ss", "notrack", "bnd",
    "rex", "rex.w", "rex.r", "rex.x", "rex.b", "rex.rx", "rex.rb",
    "rex.xb", "rex.rxb", "rex.wr", "rex.wx", "rex.wb", "rex.wrx",
    "rex.wrb", "rex.wxb", "rex.wrxb", "xacquire", "xrelease",
})

COND_JCC = frozenset({
    "jo", "jno", "jb", "jnae", "jc", "jnb", "jae", "jnc", "jz", "je",
    "jnz", "jne", "jbe", "jna", "jnbe", "ja", "js", "jns", "jp", "jpe",
    "jnp", "jpo", "jl", "jnge", "jnl", "jge", "jle", "jng", "jnle", "jg",
    "jcxz", "jecxz", "jrcxz", "loop", "loope", "loopne", "loopz", "loopnz",
})

REG_MOV_MNEMONICS = frozenset({
    "mov", "movb", "movw", "movl", "movq",
    "movss", "movsd", "movaps", "movapd", "movdqa", "movd",
    "vmovss", "vmovsd", "vmovaps", "vmovapd", "vmovdqa", "vmovd", "vmovq",
})

SEXT_ZEXT_REG_OPS = frozenset({
    "movslq", "movsxd", "movsbl", "movsbq", "movswl", "movswq",
    "movzbl", "movzbq", "movzwl", "movzwq", "cltq", "cdqe", "cltd", "cdq", "cqto",
})

XMM_REG_MOV_ONLY = frozenset({"movaps", "movapd", "movdqa"})

SIMD_SCALAR_OPS = frozenset({
    "movsd", "movss", "addsd", "addss", "subsd", "subss", "mulsd", "mulss",
    "divsd", "divss", "sqrtsd", "sqrtss", "minsd", "minss", "maxsd", "maxss",
    "ucomisd", "ucomiss", "comisd", "comiss", "cmpsd", "cmpss",
    "cvtsi2sd", "cvtsi2ss", "cvtsd2si", "cvtss2si", "cvttsd2si", "cvttss2si",
    "cvtsd2ss", "cvtss2sd", "roundsd", "roundss",
    "vmovsd", "vmovss", "vaddsd", "vaddss", "vsubsd", "vsubss", "vmulsd", "vmulss",
    "vdivsd", "vdivss", "vsqrtsd", "vsqrtss", "vminsd", "vminss", "vmaxsd", "vmaxss",
    "vucomisd", "vucomiss", "vcomisd", "vcomiss", "vcmpsd", "vcmpss",
    "vcvtsi2sd", "vcvtsi2ss", "vcvtsd2si", "vcvtss2si", "vcvttsd2si", "vcvttss2si",
    "vcvtsd2ss", "vcvtss2sd", "vroundsd", "vroundss",
    "vfmadd132sd", "vfmadd213sd", "vfmadd231sd", "vfmadd132ss", "vfmadd213ss", "vfmadd231ss",
    "vfmsub132sd", "vfmsub213sd", "vfmsub231sd", "vfmsub132ss", "vfmsub213ss", "vfmsub231ss",
    "vfnmadd132sd", "vfnmadd213sd", "vfnmadd231sd", "vfnmadd132ss", "vfnmadd213ss", "vfnmadd231ss",
})

SIMD_PACKED_MEM_OPS = frozenset({
    "movdqu", "movdqa", "movups", "movupd", "movaps", "movapd", "lddqu", "movntdq", "movntps", "movntpd",
    "movlps", "movhps", "movlpd", "movhpd", "movlhps", "movhlps",
    "vmovdqu", "vmovdqa", "vmovups", "vmovupd", "vmovaps", "vmovapd", "vlddqu",
    "vmovdqu8", "vmovdqu16", "vmovdqu32", "vmovdqu64", "vmovdqa32", "vmovdqa64",
})

SIMD_PACKED_EXACT = frozenset({
    "movmskps", "movmskpd",
    "addpd", "subpd", "mulpd", "divpd", "sqrtpd", "minpd", "maxpd", "andpd", "andnpd", "orpd", "xorpd",
    "addps", "subps", "mulps", "divps", "sqrtps", "minps", "maxps", "andps", "andnps", "orps", "xorps",
    "haddpd", "haddps", "hsubpd", "hsubps", "addsubpd", "addsubps",
    "shufps", "shufpd", "unpcklps", "unpckhps", "unpcklpd", "unpckhpd",
    "cmppd", "cmpps", "dpps", "dppd", "blendps", "blendpd", "blendvps", "blendvpd",
    "cvtdq2ps", "cvtdq2pd", "cvtps2dq", "cvtpd2dq", "cvttps2dq", "cvttpd2dq", "cvtps2pd", "cvtpd2ps",
    "pand", "pandn", "por", "pxor", "palignr", "pmovmskb", "ptest", "phaddw", "phaddd", "phsubw", "phsubd",
})

REP_STRING_OPS = frozenset({"movsb", "movsw", "movsl", "movsq", "stosb", "stosw", "stosl", "stosq", "cmpsb", "scasb"})

SIMD_PACKED_PREFIXES = (
    "padd", "psub", "pmul", "pmadd", "pavg", "pmin", "pmax", "pcmpeq", "pcmpgt",
    "pshuf", "punpck", "packus", "packss", "psll", "psrl", "psra", "pblend",
    "pinsr", "pextr", "pmovzx", "pmovsx", "pabs", "psign", "psadbw", "mpsadbw",
    "aes", "pclmul", "sha1", "sha256",
)

ZEROING_VECTOR_OPS = frozenset({"xorps", "xorpd", "pxor", "vxorps", "vxorpd", "vpxor"})
NON_MEM_OPS = frozenset({"lea", "leal", "leaq", "leaw", "prefetch", "prefetcht0", "prefetcht1", "prefetcht2", "prefetchnta", "prefetchw", "clflush"})
INT_MUL_OPS = frozenset({"imul", "imulb", "imulw", "imull", "imulq", "mul", "mulb", "mulw", "mull", "mulq", "mulx"})
INT_DIV_OPS = frozenset({"idiv", "idivb", "idivw", "idivl", "idivq", "div", "divb", "divw", "divl", "divq"})


def split_att_operands(op_str: str) -> List[str]:
    if not op_str:
        return []
    out: List[str] = []
    cur: List[str] = []
    depth = 0
    for ch in op_str:
        if ch == "(":
            depth += 1
            cur.append(ch)
        elif ch == ")":
            depth = max(0, depth - 1)
            cur.append(ch)
        elif ch == "," and depth == 0:
            tok = "".join(cur).strip()
            if tok:
                out.append(tok)
            cur = []
        else:
            cur.append(ch)
    tok = "".join(cur).strip()
    if tok:
        out.append(tok)
    return out


def strip_comment(text: str) -> str:
    idx = text.find("#")
    return text[:idx].strip() if idx >= 0 else text.strip()


def parse_insn_mnemonic_and_ops(raw_insn: str) -> Tuple[str, str]:
    clean = strip_comment(raw_insn)
    parts = clean.split()
    if not parts:
        return "", ""
    i = 0
    while i < len(parts) - 1 and parts[i].lower() in X86_PREFIXES:
        i += 1
    mnem = parts[i].lower()
    ops = " ".join(parts[i + 1 :]).strip()
    return mnem, ops


def classify_mem_operand(op: str, has_frame_pointer: bool) -> Optional[str]:
    """Return 'stack', 'rip', 'heap', or None if operand is not a memory reference."""
    if "(" not in op or ")" not in op:
        return None
    inner = op[op.find("(") + 1 : op.rfind(")")].lower()
    if "%rip" in inner:
        return "rip"
    if "%rsp" in inner or "%esp" in inner:
        return "stack"
    if has_frame_pointer and ("%rbp" in inner or "%ebp" in inner):
        return "stack"
    return "heap"


def is_pure_reg(op: str) -> bool:
    return op.startswith("%") and "(" not in op and ":" not in op


def classify_packed_simd(mnem: str, ops: List[str]) -> Optional[str]:
    """Return 'arith', 'mem', or None for packed SIMD instructions."""
    # Exclude scalar-FP register zeroing idiom: xorps %xmm0,%xmm0 / pxor %xmm0,%xmm0 / vpxor %xmm0,%xmm0,%xmm0
    if mnem in ZEROING_VECTOR_OPS:
        if len(ops) == 2 and ops[0] == ops[1]:
            return None
        if len(ops) == 3 and ops[0] == ops[1]:
            return None
    # Exclude 128-bit XMM reg-to-reg scalar copies emitted by GCC/Clang (e.g. movapd %xmm3,%xmm2)
    if mnem in XMM_REG_MOV_ONLY and len(ops) == 2 and is_pure_reg(ops[0]) and is_pure_reg(ops[1]):
        if ops[0].lower().startswith("%xmm") and ops[1].lower().startswith("%xmm"):
            return None
    if mnem in SIMD_SCALAR_OPS:
        return None
    if mnem in SIMD_PACKED_MEM_OPS:
        return "mem"
    if mnem in SIMD_PACKED_EXACT:
        return "arith"
    if mnem.startswith(SIMD_PACKED_PREFIXES):
        return "arith"
    if mnem.startswith("v") and len(mnem) >= 3:
        return "arith"
    return None


@dataclass
class FuncAsmStats:
    exists: bool = False
    symbol_names: List[str] = field(default_factory=list)
    code_bytes: int = 0
    insn_count: int = 0
    has_frame_pointer: bool = False
    stack_mem_ops: int = 0
    stack_loads: int = 0
    stack_stores: int = 0
    heap_mem_ops: int = 0
    heap_loads: int = 0
    heap_stores: int = 0
    rip_mem_ops: int = 0
    reg_moves: int = 0
    simd_packed_ops: int = 0
    simd_arith_ops: int = 0
    simd_mem_ops: int = 0
    simd_scalar_ops: int = 0
    rep_string_ops: int = 0
    cond_branches: int = 0
    uncond_branches: int = 0
    branches: int = 0
    back_edges: int = 0
    indirect_jumps: int = 0
    cmov_setcc: int = 0
    calls: int = 0
    mul_ops: int = 0
    div_ops: int = 0
    mul_div: int = 0
    lea_ops: int = 0
    push_pop: int = 0
    body_push_pop: int = 0
    sext_zext_ops: int = 0
    call_targets: Dict[str, int] = field(default_factory=dict)
    asm_lines: List[Tuple[int, str]] = field(default_factory=list)  # (vaddr, text)

    def to_dict(self) -> Dict[str, Any]:
        return {
            "exists": self.exists,
            "symbol_names": self.symbol_names,
            "code_bytes": self.code_bytes,
            "insn_count": self.insn_count,
            "has_frame_pointer": self.has_frame_pointer,
            "stack_mem_ops": self.stack_mem_ops,
            "stack_loads": self.stack_loads,
            "stack_stores": self.stack_stores,
            "heap_mem_ops": self.heap_mem_ops,
            "heap_loads": self.heap_loads,
            "heap_stores": self.heap_stores,
            "rip_mem_ops": self.rip_mem_ops,
            "reg_moves": self.reg_moves,
            "simd_packed_ops": self.simd_packed_ops,
            "simd_arith_ops": self.simd_arith_ops,
            "simd_mem_ops": self.simd_mem_ops,
            "simd_scalar_ops": self.simd_scalar_ops,
            "rep_string_ops": self.rep_string_ops,
            "cond_branches": self.cond_branches,
            "uncond_branches": self.uncond_branches,
            "branches": self.branches,
            "back_edges": self.back_edges,
            "indirect_jumps": self.indirect_jumps,
            "cmov_setcc": self.cmov_setcc,
            "calls": self.calls,
            "mul_ops": self.mul_ops,
            "div_ops": self.div_ops,
            "mul_div": self.mul_div,
            "lea_ops": self.lea_ops,
            "push_pop": self.push_pop,
            "body_push_pop": self.body_push_pop,
            "sext_zext_ops": self.sext_zext_ops,
            "call_targets": self.call_targets,
        }


def analyze_function_symbols(
    binary_path: str,
    syms: Sequence[ElfFuncSym],
    keep_asm: bool = False,
) -> FuncAsmStats:
    if not syms or not os.path.isfile(binary_path):
        return FuncAsmStats(exists=False)

    st = FuncAsmStats(exists=True, symbol_names=[s.name for s in syms])
    call_counter: Counter[str] = collections.Counter()

    for sym in syms:
        if sym.is_plt or sym.end <= sym.start:
            continue
        cmd = [
            "objdump",
            "-d",
            "--no-show-raw-insn",
            f"--start-address=0x{sym.start:x}",
            f"--stop-address=0x{sym.end:x}",
            binary_path,
        ]
        res = run_cmd(cmd, timeout_s=20.0)
        if res.returncode != 0:
            continue

        parsed: List[Tuple[int, str, str, str]] = []  # (addr, raw, mnem, ops_str)
        for line in res.stdout.splitlines():
            m = INSN_LINE_RE.match(line)
            if not m:
                continue
            addr = int(m.group(1), 16)
            if addr < sym.start or addr >= sym.end:
                continue
            raw_text = m.group(2).strip()
            mnem, ops_str = parse_insn_mnemonic_and_ops(raw_text)
            if mnem:
                parsed.append((addr, raw_text, mnem, ops_str))

        # Trim trailing alignment padding (nop*, int3)
        while parsed and (parsed[-1][2].startswith("nop") or parsed[-1][2] in ("int3", "ud2")):
            parsed.pop()

        if not parsed:
            continue

        # Estimate exact code bytes: if declared_size > 0 use it, else span to end of last real insn
        if sym.declared_size > 0:
            st.code_bytes += sym.declared_size
        else:
            last_addr = parsed[-1][0]
            st.code_bytes += max(1, min(sym.end, last_addr + 4) - parsed[0][0])

        # Detect frame pointer in prologue (first 14 instructions: mov %rsp,%rbp)
        fp_detected = False
        for _, _, mnem, ops_str in parsed[:14]:
            if mnem in ("mov", "movq") and ops_str.replace(" ", "").lower() == "%rsp,%rbp":
                fp_detected = True
                break
        if fp_detected:
            st.has_frame_pointer = True

        # Identify prologue/epilogue ranges so in-body push/pop stack-machine spills are detected!
        # Prologue ends after initial push/mov/sub frame setup (first ~14 insns or first branch/call).
        prologue_end_idx = 0
        for pi, (_, _, pmnem, pops_str) in enumerate(parsed[:16]):
            if pmnem in ("push", "pushq", "pushl", "endbr64"):
                prologue_end_idx = pi + 1
            elif pmnem in ("mov", "movq", "sub", "subq", "and", "andq") and (
                "%rsp" in pops_str or "%rbp" in pops_str
            ):
                prologue_end_idx = pi + 1
            elif pmnem in COND_JCC or pmnem in ("jmp", "jmpq", "call", "callq", "ret", "retq"):
                break

        # Epilogue pops are contiguous pops immediately preceding a ret/jmp tail-call
        epilogue_pop_indices = set()
        for pi, (_, _, pmnem, _) in enumerate(parsed):
            if pmnem in ("ret", "retq", "leave", "leaveq"):
                k = pi - 1
                while k >= 0 and parsed[k][2] in ("pop", "popq", "popl", "add", "addq", "leave", "leaveq"):
                    if parsed[k][2] in ("pop", "popq", "popl"):
                        epilogue_pop_indices.add(k)
                    k -= 1

        for insn_idx, (addr, raw_text, mnem, ops_str) in enumerate(parsed):
            if keep_asm:
                st.asm_lines.append((addr, raw_text))
            if mnem.startswith("nop") or mnem == "endbr64":
                continue

            st.insn_count += 1
            ops = split_att_operands(ops_str)

            if mnem in ("push", "pushq", "pushl", "pop", "popq", "popl"):
                st.push_pop += 1
                is_prologue_push = mnem.startswith("push") and insn_idx < prologue_end_idx
                is_epilogue_pop = mnem.startswith("pop") and insn_idx in epilogue_pop_indices
                if not is_prologue_push and not is_epilogue_pop:
                    st.body_push_pop += 1
                    st.stack_mem_ops += 1
                    if mnem.startswith("push"):
                        st.stack_stores += 1
                    else:
                        st.stack_loads += 1
                continue

            if mnem in ("lea", "leal", "leaq", "leaw"):
                st.lea_ops += 1
                continue

            if mnem in ("call", "callq"):
                st.calls += 1
                cm = CALL_TARGET_RE.search(raw_text)
                callee = cm.group(1) if cm else ("*indirect" if "*" in ops_str else ops_str)
                call_counter[callee] += 1
                continue

            if mnem in COND_JCC:
                st.cond_branches += 1
                st.branches += 1
                jm = JUMP_ADDR_RE.match(ops_str)
                if jm:
                    tgt = int(jm.group(1), 16)
                    if sym.start <= tgt < addr:
                        st.back_edges += 1
                continue

            if mnem in ("jmp", "jmpq"):
                st.uncond_branches += 1
                st.branches += 1
                if "*" in ops_str:
                    st.indirect_jumps += 1
                else:
                    jm = JUMP_ADDR_RE.match(ops_str)
                    if jm:
                        tgt = int(jm.group(1), 16)
                        if sym.start <= tgt < addr:
                            st.back_edges += 1
                continue

            if mnem.startswith("cmov") or (mnem.startswith("set") and len(mnem) <= 5):
                st.cmov_setcc += 1

            if mnem in INT_MUL_OPS:
                st.mul_ops += 1
                st.mul_div += 1
            elif mnem in INT_DIV_OPS:
                st.div_ops += 1
                st.mul_div += 1

            simd_kind = classify_packed_simd(mnem, ops)
            if simd_kind is not None:
                st.simd_packed_ops += 1
                if simd_kind == "arith":
                    st.simd_arith_ops += 1
                else:
                    st.simd_mem_ops += 1
            elif mnem in SIMD_SCALAR_OPS:
                st.simd_scalar_ops += 1

            if mnem in REP_STRING_OPS:
                st.rep_string_ops += 1

            # Pure reg-to-reg move or sign/zero extension (excludes memory operands and immediates)
            if mnem in REG_MOV_MNEMONICS and len(ops) == 2 and is_pure_reg(ops[0]) and is_pure_reg(ops[1]):
                st.reg_moves += 1
            elif mnem in SEXT_ZEXT_REG_OPS and (not ops or all(is_pure_reg(o) for o in ops)):
                st.sext_zext_ops += 1

            # Classify memory operands (stack vs heap vs rip-relative)
            if mnem not in NON_MEM_OPS:
                mem_kinds = [(idx, classify_mem_operand(op, fp_detected)) for idx, op in enumerate(ops)]
                mem_hits = [(idx, k) for idx, k in mem_kinds if k is not None]
                if mem_hits:
                    # In AT&T syntax: 2-op (src, dst) -> dst memory is store/RMW (except cmp/test)
                    is_cmp_like = mnem.startswith(("cmp", "test", "ucomi", "comi", "bt"))
                    for idx, kind in mem_hits:
                        is_dst = (len(ops) >= 2 and idx == len(ops) - 1) or (len(ops) == 1 and mnem.startswith(("inc", "dec", "neg", "not", "set", "fst", "fist")))
                        if kind == "stack":
                            st.stack_mem_ops += 1
                            if is_dst and not is_cmp_like:
                                st.stack_stores += 1
                            else:
                                st.stack_loads += 1
                        elif kind == "heap":
                            st.heap_mem_ops += 1
                            if is_dst and not is_cmp_like:
                                st.heap_stores += 1
                            else:
                                st.heap_loads += 1
                        elif kind == "rip":
                            st.rip_mem_ops += 1

    st.call_targets = dict(call_counter.most_common(12))
    return st


# ---------------------------------------------------------------------------
# Automated Root-Cause Classifier & Opportunity Scoring
# ---------------------------------------------------------------------------

TAG_CATEGORY_LABELS: Dict[str, str] = {
    "AUTO-VEC": "AUTO-VEC / SIMD",
    "REG-SPILL": "REG-SPILL / ALLOC",
    "INLINING": "MISSED INLINING",
    "LOOP-IV": "LOOP UNROLL / IV STRENGTH",
    "MEM-LICM": "REDUNDANT MEM / LICM / CSE",
    "BRANCH": "BRANCH / CMOV / SWITCH",
    "SHUTTLE-MOV": "SHUTTLE MOV / COALESCING",
    "LIBC-BUILTIN": "LIBC / BUILTIN LOWERING",
    "ISA-OTHER": "ISA / SCHED / OTHER",
}

TAG_BADGES: Dict[str, str] = {
    "AUTO-VEC": "[AUTO-VEC GAP]",
    "REG-SPILL": "[REG-SPILL / FRAME PRESSURE]",
    "INLINING": "[MISSED INLINING]",
    "LOOP-IV": "[LOOP UNROLL / IV STRENGTH]",
    "MEM-LICM": "[REDUNDANT MEM / LICM]",
    "BRANCH": "[BRANCH / SWITCH LAYOUT]",
    "SHUTTLE-MOV": "[SHUTTLE MOV BLOAT]",
    "LIBC-BUILTIN": "[LIBC / BUILTIN LOWERING]",
    "ISA-OTHER": "[ISA / SCHED / OTHER]",
}


def classify_function_gap(
    func_name: str,
    cand_ms: float,
    ref_ms: float,
    cand_asm: FuncAsmStats,
    ref_asm: FuncAsmStats,
    hot_cand_funcs: Sequence[str],
) -> Tuple[List[Tuple[str, float, str]], List[str]]:
    """
    Return:
      - weighted list of (tag_key, weight, reason_str) sorted by weight desc
      - list of display badges
    """
    delta_ms = cand_ms - ref_ms
    if delta_ms <= 0.0:
        return [], ["[CAND FASTER/PARITY]"]

    # Shared library / libc entries
    if ":" in func_name:
        if func_name.startswith(("libc:", "libm:")):
            return [("LIBC-BUILTIN", 1.0, f"extra time in {func_name} (+{delta_ms:.1f}ms)")], [TAG_BADGES["LIBC-BUILTIN"]]
        return [("ISA-OTHER", 1.0, f"external symbol {func_name}")], [TAG_BADGES["ISA-OTHER"]]

    # Function exists in candidate, eliminated/inlined in reference!
    if cand_asm.exists and not ref_asm.exists:
        reasons: List[Tuple[str, float, str]] = [
            ("INLINING", 2.5, "function exists in cand but inlined/eliminated in ref")
        ]
        if cand_asm.stack_mem_ops >= 6:
            reasons.append(("REG-SPILL", 1.0, f"cand stack_ops={cand_asm.stack_mem_ops}"))
        if cand_asm.reg_moves >= 8 and cand_asm.reg_moves / max(1, cand_asm.insn_count) >= 0.18:
            reasons.append(("SHUTTLE-MOV", 0.7, f"cand reg_mov={cand_asm.reg_moves}/{cand_asm.insn_count}"))
        reasons.sort(key=lambda x: -x[1])
        return reasons, [TAG_BADGES[k] for k, _, _ in reasons]

    if not cand_asm.exists or not ref_asm.exists:
        return [("ISA-OTHER", 1.0, "incomplete disassembly match")], [TAG_BADGES["ISA-OTHER"]]

    scored: List[Tuple[str, float, str]] = []

    # 1. Auto-Vectorization / SIMD Gap (requires actual packed SIMD arithmetic/shuffles, not just 16B struct-copy movdqu!)
    if (
        (ref_asm.simd_arith_ops >= 3 or (ref_asm.simd_packed_ops >= 8 and ref_asm.simd_arith_ops >= 1))
        and (cand_asm.simd_arith_ops == 0 or ref_asm.simd_arith_ops >= 4 * cand_asm.simd_arith_ops)
    ):
        w = 2.6 if ref_asm.simd_arith_ops >= 6 else 1.8
        scored.append((
            "AUTO-VEC",
            w,
            f"ref packed SIMD arith={ref_asm.simd_arith_ops} (tot={ref_asm.simd_packed_ops}) vs cand={cand_asm.simd_arith_ops}",
        ))

    # 2. Register Spill / Stack Frame Pressure
    cand_stack_ratio = cand_asm.stack_mem_ops / max(1, cand_asm.insn_count)
    ref_stack_ratio = ref_asm.stack_mem_ops / max(1, ref_asm.insn_count)
    if (
        (ref_asm.stack_mem_ops == 0 and cand_asm.stack_mem_ops >= 4)
        or (cand_asm.stack_mem_ops >= max(6, int(2.0 * ref_asm.stack_mem_ops) + 4))
        or (cand_stack_ratio >= 0.12 and cand_stack_ratio > ref_stack_ratio + 0.07 and cand_asm.stack_mem_ops >= 6)
    ):
        excess = cand_asm.stack_mem_ops - ref_asm.stack_mem_ops
        w = min(3.0, 1.2 + cand_stack_ratio * 5.0 + excess / 40.0)
        scored.append((
            "REG-SPILL",
            w,
            f"stack ops cand={cand_asm.stack_mem_ops} ({cand_stack_ratio*100:.0f}%) vs ref={ref_asm.stack_mem_ops} ({ref_stack_ratio*100:.0f}%)",
        ))

    # 3. Missed Inlining (cand calls > ref calls, especially internal callees)
    cand_non_plt_calls = sum(v for k, v in cand_asm.call_targets.items() if "@plt" not in k)
    ref_non_plt_calls = sum(v for k, v in ref_asm.call_targets.items() if "@plt" not in k)
    hot_set = set(hot_cand_funcs)
    hot_callees = [c for c in cand_asm.call_targets if canonical_func_name(c) in hot_set and canonical_func_name(c) != func_name]
    if cand_non_plt_calls > ref_non_plt_calls and (cand_non_plt_calls - ref_non_plt_calls >= 1):
        w = 2.2 if hot_callees else (1.5 if cand_non_plt_calls >= ref_non_plt_calls + 2 else 1.0)
        extra = f", hot callees={','.join(hot_callees[:2])}" if hot_callees else ""
        scored.append((
            "INLINING",
            w,
            f"internal calls cand={cand_non_plt_calls} vs ref={ref_non_plt_calls}{extra}",
        ))

    # 4. Builtin / memcpy / memset Lowering
    ref_mem_builtins = sum(
        v for k, v in ref_asm.call_targets.items()
        if any(b in k for b in ("memcpy", "memset", "memmove", "memcmp", "strlen"))
    )
    cand_mem_builtins = sum(
        v for k, v in cand_asm.call_targets.items()
        if any(b in k for b in ("memcpy", "memset", "memmove", "memcmp", "strlen"))
    )
    if cand_asm.rep_string_ops >= 2 and cand_asm.rep_string_ops > ref_asm.rep_string_ops:
        w = min(2.4, 1.3 + cand_asm.rep_string_ops / 30.0)
        scored.append((
            "LIBC-BUILTIN",
            w,
            f"cand rep movs/stos struct-copy={cand_asm.rep_string_ops} vs ref={ref_asm.rep_string_ops} (ref 16B simd_mem={ref_asm.simd_mem_ops})",
        ))
    elif ref_mem_builtins > cand_mem_builtins and cand_asm.back_edges > ref_asm.back_edges:
        scored.append((
            "LIBC-BUILTIN",
            1.2,
            f"ref lowers loop to mem-builtin ({ref_mem_builtins} calls) vs cand={cand_mem_builtins}",
        ))

    # 5. Loop Unrolling / IV Strength Reduction
    iv_reasons: List[str] = []
    iv_weight = 0.0
    if cand_asm.div_ops > ref_asm.div_ops:
        iv_reasons.append(f"div cand={cand_asm.div_ops} vs ref={ref_asm.div_ops}")
        iv_weight += 1.6
    if cand_asm.mul_ops > ref_asm.mul_ops and (cand_asm.mul_ops >= ref_asm.mul_ops + 2 or ref_asm.mul_ops == 0):
        iv_reasons.append(f"imul cand={cand_asm.mul_ops} vs ref={ref_asm.mul_ops} (ref lea={ref_asm.lea_ops})")
        iv_weight += 1.3
    if (
        ref_asm.simd_packed_ops < 3
        and ref_asm.insn_count >= max(cand_asm.insn_count + 20, int(1.45 * cand_asm.insn_count))
        and cand_ms > 1.25 * max(ref_ms, 0.1)
    ):
        iv_reasons.append(f"ref unrolled/specialized ({ref_asm.insn_count} vs {cand_asm.insn_count} insns)")
        iv_weight += 1.1
    if cand_asm.back_edges > ref_asm.back_edges + 1:
        iv_reasons.append(f"loop back-edges cand={cand_asm.back_edges} vs ref={ref_asm.back_edges}")
        iv_weight += 0.9
    if iv_reasons:
        scored.append(("LOOP-IV", min(2.4, iv_weight), "; ".join(iv_reasons)))

    # 6. Redundant Heap/Memory Ops (LICM / Load-CSE / DSE)
    if cand_asm.heap_mem_ops >= max(6, int(1.35 * ref_asm.heap_mem_ops) + 3):
        ratio = cand_asm.heap_mem_ops / max(1, ref_asm.heap_mem_ops)
        w = min(2.2, 0.9 + 0.4 * min(ratio, 3.0))
        scored.append((
            "MEM-LICM",
            w,
            f"heap mem ops cand={cand_asm.heap_mem_ops} vs ref={ref_asm.heap_mem_ops}",
        ))

    # 7. Branch / Switch / If-Conversion Layout
    br_reasons: List[str] = []
    br_weight = 0.0
    if ref_asm.indirect_jumps > cand_asm.indirect_jumps:
        br_reasons.append(f"ref jump-table/indirect jmp={ref_asm.indirect_jumps} vs cand={cand_asm.indirect_jumps}")
        br_weight += 1.8
    if ref_asm.cmov_setcc >= cand_asm.cmov_setcc + 3 and cand_asm.cond_branches > ref_asm.cond_branches:
        br_reasons.append(
            f"ref cmov/setcc={ref_asm.cmov_setcc} vs cand={cand_asm.cmov_setcc} "
            f"(jcc cand={cand_asm.cond_branches} vs ref={ref_asm.cond_branches})"
        )
        br_weight += 1.4
    elif cand_asm.cond_branches >= max(ref_asm.cond_branches + 4, int(1.35 * ref_asm.cond_branches)):
        br_reasons.append(f"cond branches cand={cand_asm.cond_branches} vs ref={ref_asm.cond_branches}")
        br_weight += 1.1
    if br_reasons:
        scored.append(("BRANCH", min(2.2, br_weight), "; ".join(br_reasons)))

    # 8. Shuttle Register-to-Register Move / Redundant Sign-Ext Bloat
    cand_mov_tot = cand_asm.reg_moves + cand_asm.sext_zext_ops
    ref_mov_tot = ref_asm.reg_moves + ref_asm.sext_zext_ops
    cand_mov_frac = cand_mov_tot / max(1, cand_asm.insn_count)
    ref_mov_frac = ref_mov_tot / max(1, ref_asm.insn_count)
    if (
        cand_mov_tot >= max(6, int(1.5 * ref_mov_tot) + 4)
        and cand_mov_frac >= ref_mov_frac + 0.05
    ):
        w = min(2.0, 0.8 + (cand_mov_frac - ref_mov_frac) * 5.0)
        scored.append((
            "SHUTTLE-MOV",
            w,
            f"reg-mov+sext cand={cand_asm.reg_moves}+{cand_asm.sext_zext_ops} ({cand_mov_frac*100:.0f}%) "
            f"vs ref={ref_asm.reg_moves}+{ref_asm.sext_zext_ops} ({ref_mov_frac*100:.0f}%)",
        ))

    if not scored:
        scored.append((
            "ISA-OTHER",
            1.0,
            f"insns cand={cand_asm.insn_count} vs ref={ref_asm.insn_count}, bytes {cand_asm.code_bytes} vs {ref_asm.code_bytes}",
        ))

    scored.sort(key=lambda x: -x[1])
    top_scored = scored[:3]
    badges = [TAG_BADGES[k] for k, _, _ in top_scored]
    return top_scored, badges


# ---------------------------------------------------------------------------
# Compact Hot-Annotated Side-by-Side Disassembly Printer (--dump-top-asm)
# ---------------------------------------------------------------------------

def format_hot_asm_snippet(
    asm: FuncAsmStats,
    vaddr_samples: Counter[int],
    total_func_samples: int,
    max_lines: int = 36,
) -> List[str]:
    if not asm.exists or not asm.asm_lines:
        return ["  (not present as standalone symbol in binary)"]
    lines = asm.asm_lines
    if len(lines) <= max_lines:
        chosen_indices = list(range(len(lines)))
    else:
        # Pick window centered around hottest sampled PCs (plus prologue)
        hot_idx = sorted(
            range(len(lines)),
            key=lambda i: -vaddr_samples.get(lines[i][0], 0),
        )
        selected = set(range(min(6, len(lines))))
        for hi in hot_idx:
            if len(selected) >= max_lines:
                break
            if vaddr_samples.get(lines[hi][0], 0) == 0 and len(selected) >= max_lines // 2:
                break
            for j in range(max(0, hi - 3), min(len(lines), hi + 4)):
                if len(selected) < max_lines:
                    selected.add(j)
        chosen_indices = sorted(selected)

    out: List[str] = []
    prev_i = -1
    denom = max(1, total_func_samples)
    for i in chosen_indices:
        if prev_i >= 0 and i > prev_i + 1:
            out.append(f"  ... ({i - prev_i - 1} insns omitted) ...")
        addr, text = lines[i]
        hits = vaddr_samples.get(addr, 0)
        if hits > 0:
            pct = 100.0 * hits / denom
            mark = f"{pct:4.1f}%*" if pct >= 5.0 else f"{pct:4.1f}% "
        else:
            mark = "      "
        out.append(f"  {mark} {addr:6x}: {text}")
        prev_i = i
    return out


def print_side_by_side_asm(
    item: Dict[str, Any],
    cand_label: str,
    ref_label: str,
    cand_vaddr_samples: Counter[int],
    ref_vaddr_samples: Counter[int],
) -> None:
    cand_asm: FuncAsmStats = item["_cand_asm_obj"]
    ref_asm: FuncAsmStats = item["_ref_asm_obj"]
    left = format_hot_asm_snippet(cand_asm, cand_vaddr_samples, item["cand_samples"], max_lines=34)
    right = format_hot_asm_snippet(ref_asm, ref_vaddr_samples, item["ref_samples"], max_lines=34)
    col_w = 56
    sep = "=" * (col_w * 2 + 5)
    print(f"\n{sep}")
    print(
        f"TOP GAP ASM AUTOPSY: {item['target']}::{item['function']} | "
        f"delta={item['delta_ms']:+.2f}ms ({cand_label}={item['cand_ms']:.2f}ms vs {ref_label}={item['ref_ms']:.2f}ms) | "
        f"{' '.join(item['badges'])}"
    )
    print(
        f"{(cand_label + f' ({cand_asm.insn_count} insns, {cand_asm.code_bytes}B, stack={cand_asm.stack_mem_ops}, heap={cand_asm.heap_mem_ops}, simd={cand_asm.simd_packed_ops})'):<{col_w}} | "
        f"{(ref_label + f' ({ref_asm.insn_count} insns, {ref_asm.code_bytes}B, stack={ref_asm.stack_mem_ops}, heap={ref_asm.heap_mem_ops}, simd={ref_asm.simd_packed_ops})'):<{col_w}}"
    )
    print("-" * (col_w * 2 + 5))
    n = max(len(left), len(right))
    for i in range(n):
        lstr = left[i][:col_w] if i < len(left) else ""
        rstr = right[i][:col_w] if i < len(right) else ""
        print(f"{lstr:<{col_w}} | {rstr:<{col_w}}")
    print(sep)


# ---------------------------------------------------------------------------
# Target Gap Analysis Orchestration
# ---------------------------------------------------------------------------

def analyze_target_pair(
    target: ProfileTarget,
    cand_bin: str,
    ref_bin: str,
    cand_label: str,
    ref_label: str,
    sampler_so: str,
    tmp_dir: Path,
    sample_usec: int,
    min_sample_ms: float,
    min_samples: int,
    max_runs: int,
    top_n: int,
    keep_asm: bool,
) -> Dict[str, Any]:
    cand_prof = profile_binary(
        binary_path=cand_bin,
        sampler_so=sampler_so,
        run_args=target.run_args,
        stdin_data=target.stdin_data,
        tmp_dir=tmp_dir,
        tag=f"{target.name}_cand",
        sample_usec=sample_usec,
        min_sample_ms=min_sample_ms,
        min_samples=min_samples,
        max_runs=max_runs,
    )
    ref_prof = profile_binary(
        binary_path=ref_bin,
        sampler_so=sampler_so,
        run_args=target.run_args,
        stdin_data=target.stdin_data,
        tmp_dir=tmp_dir,
        tag=f"{target.name}_ref",
        sample_usec=sample_usec,
        min_sample_ms=min_sample_ms,
        min_samples=min_samples,
        max_runs=max_runs,
    )

    output_match = (cand_prof.stdout_sig == ref_prof.stdout_sig)
    if not output_match and target.strict_output_match:
        raise RuntimeError(
            f"Output/checksum mismatch on {target.name}!\n"
            f"  {cand_label}: {cand_prof.stdout_sig!r}\n"
            f"  {ref_label}:  {ref_prof.stdout_sig!r}"
        )

    cand_elf = get_elf_resolver(cand_bin, include_plt=True)
    ref_elf = get_elf_resolver(ref_bin, include_plt=True)

    all_funcs = set(cand_prof.func_cpu_ms.keys()) | set(ref_prof.func_cpu_ms.keys())
    total_gap_ms = cand_prof.median_cpu_ms - ref_prof.median_cpu_ms

    # Rank candidate hot functions for inlining cross-reference
    hot_cand_funcs = [
        fn for fn, _ in cand_prof.func_samples.most_common(max(12, top_n))
        if ":" not in fn and not fn.startswith("[")
    ]

    # Sort all observed functions by delta_ms descending (with tiebreak by cand_ms)
    ranked_names = sorted(
        all_funcs,
        key=lambda fn: (
            -(cand_prof.func_cpu_ms.get(fn, 0.0) - ref_prof.func_cpu_ms.get(fn, 0.0)),
            -cand_prof.func_cpu_ms.get(fn, 0.0),
        ),
    )

    # Disassemble & analyze the top_n functions (plus any function with >= 2% of cand time)
    selected_names: List[str] = []
    for fn in ranked_names:
        c_ms = cand_prof.func_cpu_ms.get(fn, 0.0)
        r_ms = ref_prof.func_cpu_ms.get(fn, 0.0)
        if len(selected_names) < top_n or (c_ms >= 0.02 * max(cand_prof.median_cpu_ms, 1e-6) and (c_ms - r_ms) > 0.2):
            selected_names.append(fn)
        if len(selected_names) >= max(top_n, 16):
            break

    func_reports: List[Dict[str, Any]] = []
    for fn in selected_names:
        c_ms = cand_prof.func_cpu_ms.get(fn, 0.0)
        r_ms = ref_prof.func_cpu_ms.get(fn, 0.0)
        delta_ms = c_ms - r_ms
        c_samp = cand_prof.func_samples.get(fn, 0)
        r_samp = ref_prof.func_samples.get(fn, 0)

        is_external = ":" in fn or fn.startswith("[")
        if not is_external:
            cand_syms = cand_elf.by_canonical.get(fn, [])
            ref_syms = ref_elf.by_canonical.get(fn, [])
            cand_asm = analyze_function_symbols(cand_bin, cand_syms, keep_asm=keep_asm)
            ref_asm = analyze_function_symbols(ref_bin, ref_syms, keep_asm=keep_asm)
        else:
            cand_asm = FuncAsmStats(exists=False)
            ref_asm = FuncAsmStats(exists=False)

        weighted_tags, badges = classify_function_gap(
            func_name=fn,
            cand_ms=c_ms,
            ref_ms=r_ms,
            cand_asm=cand_asm,
            ref_asm=ref_asm,
            hot_cand_funcs=hot_cand_funcs,
        )

        ratio = (c_ms / r_ms) if r_ms > 0.05 else (float("inf") if c_ms > 0.05 else 1.0)
        pct_of_gap = (100.0 * delta_ms / total_gap_ms) if total_gap_ms > 0.05 else 0.0

        func_reports.append({
            "target": target.name,
            "function": fn,
            "cand_ms": round(c_ms, 3),
            "ref_ms": round(r_ms, 3),
            "delta_ms": round(delta_ms, 3),
            "ratio_cand_over_ref": round(ratio, 3) if math.isfinite(ratio) else None,
            "pct_of_binary_gap": round(pct_of_gap, 2),
            "cand_samples": c_samp,
            "ref_samples": r_samp,
            "badges": badges,
            "tags": [
                {"category": k, "label": TAG_CATEGORY_LABELS[k], "weight": round(w, 3), "reason": r}
                for k, w, r in weighted_tags
            ],
            "cand_asm": cand_asm.to_dict(),
            "ref_asm": ref_asm.to_dict(),
            "_cand_asm_obj": cand_asm,
            "_ref_asm_obj": ref_asm,
        })

    return {
        "target": target.name,
        "suite": target.suite,
        "output_match": output_match,
        "cand_cpu_ms": round(cand_prof.median_cpu_ms, 3),
        "ref_cpu_ms": round(ref_prof.median_cpu_ms, 3),
        "delta_cpu_ms": round(total_gap_ms, 3),
        "time_ratio": round(cand_prof.median_cpu_ms / max(ref_prof.median_cpu_ms, 1e-6), 3),
        "cand_profile": {
            "runs": cand_prof.runs,
            "total_samples": cand_prof.total_samples,
            "overflow_samples": cand_prof.overflow_samples,
            "main_samples": cand_prof.main_samples,
            "main_resolve_pct": round(cand_prof.main_resolve_pct, 2),
            "all_resolve_pct": round(cand_prof.all_resolve_pct, 2),
        },
        "ref_profile": {
            "runs": ref_prof.runs,
            "total_samples": ref_prof.total_samples,
            "overflow_samples": ref_prof.overflow_samples,
            "main_samples": ref_prof.main_samples,
            "main_resolve_pct": round(ref_prof.main_resolve_pct, 2),
            "all_resolve_pct": round(ref_prof.all_resolve_pct, 2),
        },
        "hot_functions": func_reports,
        "_cand_vaddr_samples": cand_prof.vaddr_samples,
        "_ref_vaddr_samples": ref_prof.vaddr_samples,
    }


# ---------------------------------------------------------------------------
# Terminal Tables & Corpus-Wide Opportunity Aggregator
# ---------------------------------------------------------------------------

def print_target_report(rep: Dict[str, Any], cand_label: str, ref_label: str, top_n: int) -> None:
    cp = rep["cand_profile"]
    rp = rep["ref_profile"]
    w = 138
    print("\n" + "=" * w)
    print(
        f"TARGET: {rep['target']} ({rep['suite']}) | "
        f"{cand_label}={rep['cand_cpu_ms']:.2f}ms vs {ref_label}={rep['ref_cpu_ms']:.2f}ms | "
        f"GAP={rep['delta_cpu_ms']:+.2f}ms ({rep['time_ratio']:.2f}x) | "
        f"match={'OK' if rep['output_match'] else 'DIFF'}"
    )
    print(
        f"  Samples: cand={cp['total_samples']} ({cp['runs']} runs, main resolved={cp['main_resolve_pct']:.1f}%) | "
        f"ref={rp['total_samples']} ({rp['runs']} runs, main resolved={rp['main_resolve_pct']:.1f}%)"
    )
    print("-" * w)
    print(
        f"{'Function':<28} | {'Cand ms':>7} | {'Ref ms':>7} | {'Delta':>8} | {'Ratio':>6} | {'%Gap':>6} | "
        f"{'Insn C/R':>11} | {'Stk C/R':>9} | {'Heap C/R':>9} | {'SIMD C/R':>8} | {'Tags'}"
    )
    print("-" * w)

    shown = rep["hot_functions"][:top_n]
    for fn in shown:
        name = fn["function"]
        if len(name) > 28:
            name = name[:25] + "..."
        ca = fn["cand_asm"]
        ra = fn["ref_asm"]
        ratio_s = f"{fn['ratio_cand_over_ref']:.2f}x" if fn["ratio_cand_over_ref"] is not None else "inln?"
        insn_s = f"{ca['insn_count']}/{ra['insn_count']}" if (ca["exists"] or ra["exists"]) else "-"
        stk_s = f"{ca['stack_mem_ops']}/{ra['stack_mem_ops']}" if (ca["exists"] or ra["exists"]) else "-"
        heap_s = f"{ca['heap_mem_ops']}/{ra['heap_mem_ops']}" if (ca["exists"] or ra["exists"]) else "-"
        simd_s = f"{ca['simd_packed_ops']}/{ra['simd_packed_ops']}" if (ca["exists"] or ra["exists"]) else "-"
        badges = " ".join(fn["badges"][:2])
        print(
            f"{name:<28} | {fn['cand_ms']:>7.2f} | {fn['ref_ms']:>7.2f} | {fn['delta_ms']:>+8.2f} | "
            f"{ratio_s:>6} | {fn['pct_of_binary_gap']:>5.1f}% | "
            f"{insn_s:>11} | {stk_s:>9} | {heap_s:>9} | {simd_s:>8} | {badges}"
        )
        # Compact secondary static detail line for significant gap functions
        if fn["delta_ms"] >= 0.5 and (ca["exists"] or ra["exists"]):
            reasons = " ; ".join(t["reason"] for t in fn["tags"][:2])
            rep_note = f" repmovs={ca['rep_string_ops']}/{ra['rep_string_ops']}" if (ca["rep_string_ops"] or ra["rep_string_ops"]) else ""
            copies_note = f" (x{len(ca['symbol_names'])} TU copies)" if len(ca["symbol_names"]) > 1 else ""
            print(
                f"    -> bytes={ca['code_bytes']}/{ra['code_bytes']} mov={ca['reg_moves']}/{ra['reg_moves']} "
                f"sext={ca['sext_zext_ops']}/{ra['sext_zext_ops']} br={ca['cond_branches']}/{ra['cond_branches']} "
                f"cmov={ca['cmov_setcc']}/{ra['cmov_setcc']} calls={ca['calls']}/{ra['calls']} "
                f"muldiv={ca['mul_div']}/{ra['mul_div']}{rep_note}{copies_note} | {reasons}"
            )
    print("=" * w)


def compute_corpus_opportunities(target_reports: Sequence[Dict[str, Any]]) -> Dict[str, Any]:
    weighted_ms: Dict[str, float] = collections.defaultdict(float)
    primary_ms: Dict[str, float] = collections.defaultdict(float)
    func_counts: Dict[str, int] = collections.defaultdict(int)
    examples: Dict[str, List[Tuple[float, str]]] = collections.defaultdict(list)

    total_positive_gap_ms = 0.0
    total_binary_gap_ms = sum(max(0.0, r["delta_cpu_ms"]) for r in target_reports)

    for rep in target_reports:
        tname = rep["target"]
        for fn in rep["hot_functions"]:
            d_ms = float(fn["delta_ms"])
            if d_ms <= 0.0:
                continue
            tags = fn["tags"]
            if not tags:
                continue
            total_positive_gap_ms += d_ms
            w_sum = sum(float(t["weight"]) for t in tags) or 1.0
            primary_cat = tags[0]["category"]
            primary_ms[primary_cat] += d_ms
            for t in tags:
                cat = t["category"]
                share = d_ms * (float(t["weight"]) / w_sum)
                weighted_ms[cat] += share
                func_counts[cat] += 1
                examples[cat].append((share, f"{tname}:{fn['function']} (+{d_ms:.1f}ms)"))

    ranked = sorted(weighted_ms.items(), key=lambda x: -x[1])
    rows: List[Dict[str, Any]] = []
    for cat, est_ms in ranked:
        pct = (100.0 * est_ms / total_positive_gap_ms) if total_positive_gap_ms > 0.0 else 0.0
        top_ex = [lbl for _, lbl in sorted(examples[cat], key=lambda x: -x[0])[:3]]
        rows.append({
            "category": cat,
            "label": TAG_CATEGORY_LABELS.get(cat, cat),
            "est_saveable_ms": round(est_ms, 3),
            "primary_attributed_ms": round(primary_ms[cat], 3),
            "pct_of_positive_gap": round(pct, 2),
            "hot_func_count": func_counts[cat],
            "top_examples": top_ex,
        })

    return {
        "total_binary_gap_ms": round(total_binary_gap_ms, 3),
        "total_attributed_positive_func_gap_ms": round(total_positive_gap_ms, 3),
        "breakdown": rows,
    }


def print_corpus_opportunity_leaderboard(
    opp: Dict[str, Any],
    cand_label: str,
    ref_label: str,
    num_targets: int,
) -> None:
    w = 126
    print("\n" + "=" * w)
    print(
        f"CORPUS OPTIMIZATION OPPORTUNITY BREAKDOWN ({num_targets} target(s): {cand_label} vs {ref_label})"
    )
    print(
        f"  Total binary runtime gap: {opp['total_binary_gap_ms']:.2f} ms | "
        f"Hot-function positive gap attributed: {opp['total_attributed_positive_func_gap_ms']:.2f} ms"
    )
    print("-" * w)
    print(
        f"{'Optimization Category':<28} | {'Est. Save ms':>12} | {'% of Gap':>8} | "
        f"{'Primary ms':>10} | {'#Funcs':>6} | {'Top Bottleneck Functions'}"
    )
    print("-" * w)
    for row in opp["breakdown"]:
        ex_str = ", ".join(row["top_examples"])
        if len(ex_str) > 52:
            ex_str = ex_str[:49] + "..."
        print(
            f"{row['label']:<28} | {row['est_saveable_ms']:>12.2f} | {row['pct_of_positive_gap']:>7.1f}% | "
            f"{row['primary_attributed_ms']:>10.2f} | {row['hot_func_count']:>6d} | {ex_str}"
        )
    print("=" * w)


# ---------------------------------------------------------------------------
# CLI Entry Point
# ---------------------------------------------------------------------------

def build_arg_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description="Function-Level PC-Sampling & x86-64 Codegen-Gap Autopsy Profiler for gpucc."
    )
    p.add_argument(
        "--suite",
        choices=("micro", "apps", "all", "none"),
        default=None,
        help="Built-in benchmark suite: micro, apps, all, or none (default: micro if no --bin-pair/--sources/--manifest)",
    )
    p.add_argument(
        "--filter",
        default="",
        help="Comma-separated case-insensitive substring filters on target names (e.g. zlib,lua,zstd,sqlite)",
    )
    p.add_argument(
        "--candidate",
        default="gpucc-client:-O3",
        help="Candidate compiler:opt mode (default: gpucc-client:-O3)",
    )
    p.add_argument(
        "--reference",
        default="gcc:-O3",
        help="Reference compiler:opt mode (default: gcc:-O3)",
    )
    p.add_argument(
        "--bin-pair",
        action="append",
        default=[],
        help="Profile prebuilt binary pair as <cand_bin>:<ref_bin> or <name>=<cand_bin>:<ref_bin> (repeatable)",
    )
    p.add_argument(
        "--manifest",
        default=None,
        help="JSON manifest of targets/bin-pairs (interoperable with eval_realworld_suite.py --keep-bins)",
    )
    p.add_argument(
        "--sources",
        nargs="+",
        default=None,
        help="Compile and profile arbitrary C source file(s) with candidate vs reference",
    )
    p.add_argument("--target-name", default="custom", help="Name for --sources target (default: custom)")
    p.add_argument("--cflags", default="", help="Extra compile flags for --sources (quoted string)")
    p.add_argument("--ldflags", default="", help="Extra link flags for --sources (quoted string)")
    p.add_argument("--run-args", default="", help="Runtime arguments for --bin-pair or --sources (quoted string)")
    p.add_argument("--stdin-file", default=None, help="Stdin file for --bin-pair or --sources")

    p.add_argument("--quick", action="store_true", help="Smaller app inputs for rapid profiling turnaround")
    p.add_argument("--sample-usec", type=int, default=250, help="ITIMER_PROF interval in microseconds (default: 250)")
    p.add_argument(
        "--min-sample-ms",
        type=float,
        default=500.0,
        help="Minimum accumulated CPU ms per profiled binary across repeats (default: 500)",
    )
    p.add_argument(
        "--min-samples",
        type=int,
        default=120,
        help="Minimum accumulated SIGPROF samples per profiled binary (default: 120)",
    )
    p.add_argument(
        "--max-profile-runs",
        type=int,
        default=40,
        help="Maximum profiling repetitions per binary for short targets (default: 40)",
    )
    p.add_argument("--top", type=int, default=10, help="Top N hot functions to report per target (default: 10)")
    p.add_argument(
        "--dump-top-asm",
        type=int,
        default=0,
        help="Print side-by-side hot-annotated x86-64 disassembly for the top K worst gap functions across corpus",
    )
    p.add_argument("--json-out", default=None, help="Write full structured autopsy report to JSON path")
    p.add_argument("--verify", action="store_true", help="Pass --verify to gpucc / gpucc-client")
    p.add_argument("--sampler-so", default=None, help="Optional path to libgpucc_pcsample.so")
    p.add_argument(
        "--daemon-sock",
        default=None,
        help="Private Unix domain socket path for gpucc-client (always stopped cleanly in finally:)",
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
        help="Parallel worker threads for multi-file CPU builds",
    )
    return p


def filter_targets(targets: List[ProfileTarget], filter_csv: str) -> List[ProfileTarget]:
    if not filter_csv.strip():
        return targets
    needles = [tok.strip().lower() for tok in filter_csv.split(",") if tok.strip()]
    return [t for t in targets if any(n in t.name.lower() for n in needles)]


def strip_internal_keys(obj: Any) -> Any:
    if isinstance(obj, dict):
        return {k: strip_internal_keys(v) for k, v in obj.items() if not k.startswith("_")}
    if isinstance(obj, list):
        return [strip_internal_keys(v) for v in obj]
    return obj


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = build_arg_parser().parse_args(argv)
    cand_mode = parse_mode(args.candidate)
    ref_mode = parse_mode(args.reference)

    has_external = bool(args.bin_pair or args.manifest or args.sources)
    suite = args.suite if args.suite is not None else ("none" if has_external else "micro")

    sampler_so = ensure_sampler_so(args.sampler_so)

    tmp_dir = Path(f"/tmp/gpucc_codegen_gaps_{os.getpid()}")
    shutil.rmtree(tmp_dir, ignore_errors=True)
    tmp_dir.mkdir(parents=True, exist_ok=True)

    driver = BuildDriver(
        gpucc_bin=args.gpucc_bin,
        gpucc_client_bin=args.gpucc_client_bin,
        daemon_sock=args.daemon_sock,
        verify=args.verify,
        jobs=args.jobs,
        tmp_dir=tmp_dir,
    )

    t0 = time.perf_counter()
    try:
        targets: List[ProfileTarget] = []
        if suite in ("micro", "all"):
            targets.extend(discover_micro_targets(REPO_ROOT, quick=args.quick))
        if suite in ("apps", "all"):
            targets.extend(discover_app_targets(Path(args.benchmarks_dir), tmp_dir, quick=args.quick))
        if args.manifest:
            targets.extend(load_manifest_targets(args.manifest))

        extra_args = tuple(shlex.split(args.run_args)) if args.run_args else ()
        stdin_custom = Path(args.stdin_file).read_text(encoding="utf-8", errors="replace") if args.stdin_file else None

        if args.sources:
            targets.append(
                ProfileTarget(
                    name=args.target_name,
                    suite="sources",
                    sources=[str(Path(s).resolve()) for s in args.sources],
                    common_flags=shlex.split(args.cflags) if args.cflags else [],
                    link_flags=shlex.split(args.ldflags) if args.ldflags else [],
                    run_args=extra_args,
                    stdin_data=stdin_custom,
                )
            )

        for idx, pair in enumerate(args.bin_pair):
            if "=" in pair:
                pname, rest = pair.split("=", 1)
            else:
                pname, rest = f"pair_{idx}", pair
            if ":" not in rest:
                raise ValueError(f"--bin-pair must be <cand>:<ref> or <name>=<cand>:<ref>, got {pair!r}")
            cbin, rbin = rest.split(":", 1)
            if pname == f"pair_{idx}":
                pname = Path(cbin).stem
            targets.append(
                ProfileTarget(
                    name=pname,
                    suite="binpair",
                    run_args=extra_args,
                    stdin_data=stdin_custom,
                    cand_bin=cbin,
                    ref_bin=rbin,
                    strict_output_match=False,
                )
            )

        targets = filter_targets(targets, args.filter)
        if not targets:
            print(f"ERROR: No targets matched (suite={suite}, filter={args.filter!r})", file=sys.stderr)
            return 2

        need_compile = any(t.cand_bin is None or t.ref_bin is None for t in targets)
        if need_compile and (cand_mode.compiler == "gpucc-client" or ref_mode.compiler == "gpucc-client"):
            driver.warmup_daemon()

        print(
            f"=== gpucc Function-Level Codegen-Gap Autopsy Profiler | "
            f"cand={cand_mode.label} vs ref={ref_mode.label} | "
            f"targets={len(targets)} | sample_usec={args.sample_usec} | "
            f"min_sample_ms={args.min_sample_ms:.0f} ===",
            flush=True,
        )

        target_reports: List[Dict[str, Any]] = []
        keep_asm = args.dump_top_asm > 0

        for idx, target in enumerate(targets, 1):
            print(f"\n[{idx:02d}/{len(targets):02d}] Building & profiling {target.name} ({target.suite})...", flush=True)
            t_work = tmp_dir / f"target_{target.name}"
            t_work.mkdir(parents=True, exist_ok=True)
            try:
                cand_bin = target.cand_bin or driver.build_target(target, cand_mode, t_work)
                ref_bin = target.ref_bin or driver.build_target(target, ref_mode, t_work)

                rep = analyze_target_pair(
                    target=target,
                    cand_bin=cand_bin,
                    ref_bin=ref_bin,
                    cand_label=cand_mode.label,
                    ref_label=ref_mode.label,
                    sampler_so=sampler_so,
                    tmp_dir=t_work,
                    sample_usec=args.sample_usec,
                    min_sample_ms=args.min_sample_ms,
                    min_samples=args.min_samples,
                    max_runs=args.max_profile_runs,
                    top_n=args.top,
                    keep_asm=keep_asm,
                )
                print_target_report(rep, cand_mode.label, ref_mode.label, top_n=args.top)
                target_reports.append(rep)
            finally:
                shutil.rmtree(t_work, ignore_errors=True)

        opp = compute_corpus_opportunities(target_reports)
        print_corpus_opportunity_leaderboard(opp, cand_mode.label, ref_mode.label, len(target_reports))

        if args.dump_top_asm > 0:
            all_hot: List[Tuple[Dict[str, Any], Counter[int], Counter[int]]] = []
            for rep in target_reports:
                for fn in rep["hot_functions"]:
                    if fn["delta_ms"] > 0 and (fn["cand_asm"]["exists"] or fn["ref_asm"]["exists"]):
                        all_hot.append((fn, rep["_cand_vaddr_samples"], rep["_ref_vaddr_samples"]))
            all_hot.sort(key=lambda x: -x[0]["delta_ms"])
            for fn, cv, rv in all_hot[: args.dump_top_asm]:
                print_side_by_side_asm(fn, cand_mode.label, ref_mode.label, cv, rv)

        wall_s = round(time.perf_counter() - t0, 3)
        if args.json_out:
            payload = {
                "meta": {
                    "candidate": cand_mode.label,
                    "reference": ref_mode.label,
                    "suite": suite,
                    "filter": args.filter,
                    "sample_usec": args.sample_usec,
                    "min_sample_ms": args.min_sample_ms,
                    "min_samples": args.min_samples,
                    "wall_time_s": wall_s,
                    "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                },
                "corpus_opportunities": opp,
                "targets": strip_internal_keys(target_reports),
            }
            out_p = Path(args.json_out)
            out_p.parent.mkdir(parents=True, exist_ok=True)
            out_p.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
            print(f"\nSaved codegen-gap autopsy JSON -> {out_p} (wall time: {wall_s:.2f}s)", flush=True)
        else:
            print(f"\nCompleted codegen-gap autopsy in {wall_s:.2f}s.", flush=True)

        return 0
    finally:
        driver.stop_daemon()
        shutil.rmtree(tmp_dir, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
