#!/usr/bin/env python3
"""
Generated Code Quality Benchmark: gpucc (-O0/-O1/-O2/-O3) vs GCC (-O0/-O2) vs Clang (-O0/-O2).
Compares both:
  1. Emitted .text machine-code size (bytes)
  2. Live x86-64 execution runtime on real workloads (zlib, Lua 5.4 VM, zstd, mbedTLS SHA-256, SQLite 3.47)
"""
import concurrent.futures
import glob
import json
import os
import shutil
import signal
import subprocess
import time
from typing import List, Optional, Tuple

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _find_main_repo_root(worktree_root: str) -> str:
    dot_git = os.path.join(worktree_root, ".git")
    if os.path.isfile(dot_git):
        try:
            with open(dot_git, "r", encoding="utf-8") as f:
                line = f.readline().strip()
            if line.startswith("gitdir:"):
                gdir = line.split(":", 1)[1].strip()
                if not os.path.isabs(gdir):
                    gdir = os.path.normpath(os.path.join(worktree_root, gdir))
                marker = os.sep + os.path.join(".git", "worktrees") + os.sep
                if marker in gdir:
                    return gdir.split(marker, 1)[0]
        except OSError:
            pass
    return worktree_root


MAIN_ROOT = _find_main_repo_root(ROOT)
BENCH = os.environ.get(
    "GPUCC_BENCHMARKS_DIR",
    os.path.join(ROOT, "benchmarks")
    if os.path.isdir(os.path.join(ROOT, "benchmarks"))
    else os.path.join(MAIN_ROOT, "benchmarks"),
)
GPUCC = os.environ.get(
    "GPUCC_BIN",
    os.path.join(ROOT, "build/gpucc")
    if os.path.isfile(os.path.join(ROOT, "build/gpucc"))
    else os.path.join(MAIN_ROOT, "build/gpucc"),
)
RESULTS_DIR = os.path.join(ROOT, "results")


def run_checked(
    cmd: List[str],
    timeout: float = 180.0,
    input_str: Optional[str] = None,
) -> Tuple[str, str, float]:
    t0 = time.perf_counter()
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.PIPE if input_str is not None else subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        start_new_session=True,
    )
    try:
        out, err = proc.communicate(input=input_str, timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        try:
            proc.communicate(timeout=2.0)
        except subprocess.TimeoutExpired:
            proc.kill()
        raise RuntimeError(f"Timeout ({timeout}s) running {cmd}") from exc
    dt = time.perf_counter() - t0
    if proc.returncode != 0:
        raise RuntimeError(f"Command failed (rc={proc.returncode}) {cmd}: {(err or out)[:400]}")
    return out, err, dt


def sum_text_bytes(obj_dir: str) -> int:
    total = 0
    for o in sorted(glob.glob(os.path.join(obj_dir, "*.o"))):
        out, _, _ = run_checked(["size", o], timeout=15.0)
        lines = out.splitlines()
        if len(lines) >= 2:
            total += int(lines[1].split()[0])
    return total


def build_objs(
    name: str,
    files: List[str],
    gpu_flags: List[str],
    cpu_flags: List[str],
    mode: str,
    tmp_root: str,
) -> Tuple[str, int]:
    out_dir = os.path.join(tmp_root, f"objs_{name}_{mode}")
    shutil.rmtree(out_dir, ignore_errors=True)
    os.makedirs(out_dir, exist_ok=True)
    comp, opt = mode.split("_", 1)
    if comp == "gpucc":
        cmd = [GPUCC, opt, "--outdir", out_dir] + gpu_flags + files
        run_checked(cmd, timeout=180.0)
    else:
        max_workers = min(8, os.cpu_count() or 4, max(1, len(files)))

        def _compile_one(item: Tuple[int, str]) -> None:
            idx, src = item
            obj = os.path.join(out_dir, f"{idx:04d}.o")
            run_checked([comp] + cpu_flags + [opt, "-c", "-w", src, "-o", obj], timeout=180.0)

        with concurrent.futures.ThreadPoolExecutor(max_workers=max_workers) as pool:
            list(pool.map(_compile_one, enumerate(files)))
    return out_dir, sum_text_bytes(out_dir)


def run_timed(cmd: List[str], input_str: Optional[str] = None, reps: int = 3) -> Tuple[float, str]:
    times: List[float] = []
    last_out = ""
    for _ in range(reps):
        out, _, dt = run_checked(cmd, timeout=120.0, input_str=input_str)
        times.append(dt)
        last_out = out.strip()
    times.sort()
    return round(times[len(times) // 2], 4), last_out


def write_harnesses(tmp_root: str) -> Tuple[str, str, str]:
    zlib_h = os.path.join(tmp_root, "rt_zlib_bench.c")
    zstd_h = os.path.join(tmp_root, "rt_zstd_bench.c")
    mbed_h = os.path.join(tmp_root, "rt_mbed_bench.c")

    with open(zlib_h, "w", encoding="utf-8") as f:
        f.write(r"""
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>
#include "zlib.h"
int main(void) {
    size_t N = 4 * 1024 * 1024;
    unsigned char *src = malloc(N), *dst = malloc(N + 65536), *chk = malloc(N);
    for (size_t i = 0; i < N; i++) src[i] = (unsigned char)((i * 31 + (i >> 7)) & 0x3F);
    uLongf dlen = (uLongf)(N + 65536), clen = (uLongf)N;
    assert(compress2(dst, &dlen, src, (uLong)N, 6) == Z_OK);
    assert(uncompress(chk, &clen, dst, dlen) == Z_OK);
    assert(clen == N && memcmp(src, chk, N) == 0);
    printf("zlib 4MB->%lu OK\n", (unsigned long)dlen);
    free(src); free(dst); free(chk);
    return 0;
}
""")
    with open(zstd_h, "w", encoding="utf-8") as f:
        f.write(r"""
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>
#include "zstd.h"
int main(void) {
    size_t N = 4 * 1024 * 1024;
    unsigned char *src = malloc(N), *dst = malloc(N + 65536), *chk = malloc(N);
    for (size_t i = 0; i < N; i++) src[i] = (unsigned char)((i * 31 + (i >> 7)) & 0x3F);
    size_t csz = ZSTD_compress(dst, N + 65536, src, N, 3);
    assert(!ZSTD_isError(csz));
    size_t dsz = ZSTD_decompress(chk, N, dst, csz);
    assert(dsz == N && memcmp(src, chk, N) == 0);
    printf("zstd 4MB->%zu OK\n", csz);
    free(src); free(dst); free(chk);
    return 0;
}
""")
    with open(mbed_h, "w", encoding="utf-8") as f:
        f.write(r"""
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>
#include "mbedtls/sha256.h"
int main(void) {
    size_t N = 16 * 1024 * 1024;
    unsigned char *buf = malloc(N);
    for (size_t i = 0; i < N; i++) buf[i] = (unsigned char)(i & 0xFF);
    unsigned char out[32];
    assert(mbedtls_sha256_ret(buf, N, out, 0) == 0);
    printf("sha256_16MB=%02x%02x%02x%02x OK\n", out[0], out[1], out[2], out[3]);
    free(buf);
    return 0;
}
""")
    return zlib_h, zstd_h, mbed_h


def main() -> None:
    os.makedirs(RESULTS_DIR, exist_ok=True)
    tmp_root = f"/tmp/gpucc_rt_bench_{os.getpid()}"
    os.makedirs(tmp_root, exist_ok=True)

    modes = [
        "gpucc_-O0",
        "gpucc_-O1",
        "gpucc_-O2",
        "gpucc_-O3",
        "gcc_-O0",
        "gcc_-O2",
        "clang_-O0",
        "clang_-O2",
    ]
    out = {}

    try:
        zlib_h, zstd_h, mbed_h = write_harnesses(tmp_root)

        # 1. zlib 4MB compress+decompress
        zlib_files = sorted([
            f for f in glob.glob(f"{BENCH}/zlib-1.3.1/*.c")
            if os.path.basename(f) not in ("example.c", "minigzip.c")
        ])
        zlib_gf = [f"-I{BENCH}/zlib-1.3.1", "-DHAVE_UNISTD_H", "-D_LARGEFILE64_SOURCE=1"]
        zlib_cf = zlib_gf + ["-std=c99"]

        # 2. Lua 5.4.7 VM fib(32)
        lua_files = sorted([
            f for f in glob.glob(f"{BENCH}/lua-5.4.7/src/*.c")
            if os.path.basename(f) != "luac.c"
        ])
        lua_gf = [f"-I{BENCH}/lua-5.4.7/src", "-DLUA_USE_POSIX"]
        lua_cf = lua_gf + ["-std=c99"]

        # 3. zstd 4MB compress+decompress
        zstd_files = sorted([
            f for f in glob.glob(f"{BENCH}/zstd-1.5.6/lib/**/*.c", recursive=True)
            if "/legacy/" not in f
        ])
        zstd_gf = [
            f"-I{BENCH}/zstd-1.5.6/lib",
            f"-I{BENCH}/zstd-1.5.6/lib/common",
            "-DZSTD_DISABLE_ASM",
            "-DXXH_NAMESPACE=ZSTD_",
        ]
        zstd_cf = zstd_gf + ["-std=c99"]

        # 4. mbedTLS 16MB SHA-256
        mbed_files = sorted(glob.glob(f"{BENCH}/mbedtls-2.28.9/library/*.c"))
        mbed_gf = [
            f"-I{BENCH}/mbedtls-2.28.9/include",
            f"-I{BENCH}/mbedtls-2.28.9/library",
            "-D_POSIX_C_SOURCE=200112L",
        ]
        mbed_cf = mbed_gf + ["-std=c99"]

        # 5. SQLite 3.47 10K-row insert+aggregate query
        sql_files = [
            f"{BENCH}/sqlite-amalgamation-3470200/sqlite3.c",
            f"{BENCH}/sqlite-amalgamation-3470200/shell.c",
        ]
        sql_gf = [
            f"-I{BENCH}/sqlite-amalgamation-3470200",
            "-D_GNU_SOURCE",
            "-DSQLITE_THREADSAFE=1",
            "-DSQLITE_OMIT_LOAD_EXTENSION",
        ]
        sql_cf = sql_gf + ["-std=c99"]
        sql_script = (
            "CREATE TABLE t(id INTEGER PRIMARY KEY, k INTEGER, v TEXT);\n"
            "BEGIN;\n"
            + "".join(f"INSERT INTO t VALUES({i},{(i*37)%1000},'row_{i}');\n" for i in range(10000))
            + "COMMIT;\n"
            "SELECT COUNT(*), SUM(k), AVG(k) FROM t WHERE k > 250;\n"
            "SELECT k, COUNT(*) FROM t GROUP BY k ORDER BY COUNT(*) DESC LIMIT 5;\n"
        )

        suites = [
            ("zlib", zlib_files, zlib_gf, zlib_cf),
            ("lua", lua_files, lua_gf, lua_cf),
            ("zstd", zstd_files, zstd_gf, zstd_cf),
            ("mbedtls", mbed_files, mbed_gf, mbed_cf),
            ("sqlite", sql_files, sql_gf, sql_cf),
        ]

        for name, files, gf, cf in suites:
            out[name] = {}
            print(f"\n=== Runtime & Code Size: {name} ===", flush=True)
            for m in modes:
                odir, text_sz = build_objs(name, files, gf, cf, m, tmp_root)
                objs = sorted(glob.glob(os.path.join(odir, "*.o")))
                exe = os.path.join(tmp_root, f"rt_exe_{name}_{m}")
                if name == "zlib":
                    run_checked(["gcc", "-O2", f"-I{BENCH}/zlib-1.3.1", zlib_h] + objs + ["-o", exe])
                    dt, msg = run_timed([exe])
                elif name == "lua":
                    run_checked(["gcc"] + objs + ["-lm", "-o", exe])
                    dt, msg = run_timed([
                        exe,
                        "-e",
                        "local function fib(n) if n<2 then return n end return fib(n-1)+fib(n-2) end print(fib(32))",
                    ])
                elif name == "zstd":
                    run_checked(["gcc", "-O2", f"-I{BENCH}/zstd-1.5.6/lib", zstd_h] + objs + ["-lpthread", "-o", exe])
                    dt, msg = run_timed([exe])
                elif name == "mbedtls":
                    run_checked(["gcc", "-O2", f"-I{BENCH}/mbedtls-2.28.9/include", mbed_h] + objs + ["-o", exe])
                    dt, msg = run_timed([exe])
                elif name == "sqlite":
                    run_checked(["gcc"] + objs + ["-lm", "-lpthread", "-ldl", "-o", exe])
                    dt, msg = run_timed([exe, ":memory:"], input_str=sql_script)
                else:
                    raise ValueError(f"Unknown suite: {name}")

                first_line = msg.splitlines()[0] if msg else ""
                out[name][m] = {"text_bytes": text_sz, "runtime_s": dt, "out": first_line}
                print(
                    f"  {m:<11}: .text={text_sz/1024:>8.1f} KB | runtime={dt:>7.4f}s | {first_line}",
                    flush=True,
                )
                shutil.rmtree(odir, ignore_errors=True)
                if os.path.exists(exe):
                    os.remove(exe)

        with open(os.path.join(RESULTS_DIR, "runtime_benchmarks.json"), "w", encoding="utf-8") as f:
            json.dump(out, f, indent=2)
        print("\nSAVED results/runtime_benchmarks.json!", flush=True)
    finally:
        shutil.rmtree(tmp_root, ignore_errors=True)


if __name__ == "__main__":
    main()
