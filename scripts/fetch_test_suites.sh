#!/usr/bin/env bash
# Fetch and curate open-source C99 conformance test suites:
#   1. c-testsuite (https://github.com/c-testsuite/c-testsuite)
#   2. GCC gcc.c-torture/execute (via sparse shallow clone of gcc-mirror/gcc)
#
# Both suites are validated in parallel against BOTH:
#   - gcc -std=gnu99 -O0 -w -lm
#   - clang -std=gnu99 -O0 -w -fsanitize=undefined -fno-sanitize-recover=undefined -lm
# Any file failing either compiler or UBSan (or producing mismatched stdout)
# is recorded in <suite>/excluded_non_standard.txt so the active suite is
# 100% portable and UB-free.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CONF_DIR="${REPO_ROOT}/tests/conformance"
CT_DEST="${CONF_DIR}/c-testsuite"
GT_DEST="${CONF_DIR}/gcc-torture"

JOBS="${JOBS:-64}"
TMP_DIR="/tmp/gpucc_phase1_fetch_$$"

cleanup() {
    rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

mkdir -p "${TMP_DIR}" "${CONF_DIR}"

echo "[1/4] Fetching c-testsuite..."
git clone --depth 1 https://github.com/c-testsuite/c-testsuite.git "${TMP_DIR}/c-testsuite"
rm -rf "${CT_DEST}"
mkdir -p "${CT_DEST}"
cp "${TMP_DIR}/c-testsuite/LICENSE" "${CT_DEST}/LICENSE"
cp "${TMP_DIR}/c-testsuite/tests/single-exec/"*.c "${CT_DEST}/"
cp "${TMP_DIR}/c-testsuite/tests/single-exec/"*.c.expected "${CT_DEST}/" 2>/dev/null || true
cp "${TMP_DIR}/c-testsuite/tests/single-exec/"*.c.tags "${CT_DEST}/" 2>/dev/null || true

echo "[2/4] Fetching GCC gcc.c-torture/execute (sparse shallow checkout)..."
git clone --depth 1 --filter=blob:none --sparse \
    https://github.com/gcc-mirror/gcc.git "${TMP_DIR}/gcc_sparse"
git -C "${TMP_DIR}/gcc_sparse" sparse-checkout set gcc/testsuite/gcc.c-torture/execute
rm -rf "${GT_DEST}"
mkdir -p "${GT_DEST}"
GT_SRC="${TMP_DIR}/gcc_sparse/gcc/testsuite/gcc.c-torture/execute"
cp "${GT_SRC}/"*.c "${GT_DEST}/"
cp "${GT_SRC}/"*.h "${GT_DEST}/" 2>/dev/null || true
if [ -f "${TMP_DIR}/gcc_sparse/COPYING3" ]; then
    cp "${TMP_DIR}/gcc_sparse/COPYING3" "${GT_DEST}/COPYING3"
fi

echo "[3/4] Curating c-testsuite and gcc-torture with gcc + clang(UBSan) (-j ${JOBS})..."
python3 - "${CT_DEST}" "${GT_DEST}" "${JOBS}" <<'PYEOF'
import concurrent.futures
import glob
import os
import signal
import subprocess
import sys
import tempfile
import time

ct_dest = sys.argv[1]
gt_dest = sys.argv[2]
jobs = int(sys.argv[3])


def run_cmd(cmd, timeout, cwd=None):
    p = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        cwd=cwd,
        start_new_session=True,
    )
    try:
        out, err = p.communicate(timeout=timeout)
        return p.returncode, out, err, False
    except subprocess.TimeoutExpired:
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        p.communicate()
        return -1, b"", b"timeout", True


def first_line(raw: bytes) -> str:
    txt = raw.decode("utf-8", "replace").strip()
    if not txt:
        return ""
    line = txt.splitlines()[0].strip()
    return line.replace("\t", " ")[:160]


def curate_one(args):
    src, inc_dir, expected_path = args
    base = os.path.basename(src)
    with tempfile.TemporaryDirectory(prefix="gpucc_phase1_cur_") as td:
        g_bin = os.path.join(td, "g.out")
        c_bin = os.path.join(td, "c.out")
        run_g = os.path.join(td, "run_g")
        run_c = os.path.join(td, "run_c")
        os.makedirs(run_g, exist_ok=True)
        os.makedirs(run_c, exist_ok=True)

        # 1. GCC golden compile & run
        rc, _, err, to = run_cmd(
            ["gcc", "-std=gnu99", "-O0", "-w", f"-I{inc_dir}", src, "-lm", "-o", g_bin],
            timeout=5,
        )
        if to:
            return base, False, "gcc compile timeout (>5s)"
        if rc != 0:
            return base, False, f"gcc compile fail: {first_line(err)}"

        g_rc, g_out, _, to = run_cmd([g_bin], timeout=3, cwd=run_g)
        if to:
            return base, False, "gcc exec timeout (>3s)"
        if g_rc != 0:
            return base, False, f"gcc exec nonzero exit ({g_rc})"

        if expected_path and os.path.exists(expected_path):
            with open(expected_path, "rb") as ef:
                exp = ef.read()
            if g_out != exp:
                return base, False, "gcc stdout mismatch vs .expected"

        # 2. Clang + UBSan compile & run
        rc, _, err, to = run_cmd(
            [
                "clang", "-std=gnu99", "-O0", "-w",
                "-fsanitize=undefined", "-fno-sanitize-recover=undefined",
                f"-I{inc_dir}", src, "-lm", "-o", c_bin,
            ],
            timeout=5,
        )
        if to:
            return base, False, "clang compile timeout (>5s)"
        if rc != 0:
            return base, False, f"clang compile fail: {first_line(err)}"

        c_rc, c_out, c_err, to = run_cmd([c_bin], timeout=3, cwd=run_c)
        if to:
            return base, False, "clang+ubsan exec timeout (>3s)"
        if c_rc != 0:
            msg = first_line(c_err) or f"exit {c_rc}"
            return base, False, f"clang+ubsan exec fail: {msg}"

        if c_out != g_out:
            return base, False, "stdout mismatch between gcc and clang"

        return base, True, "ok"


def curate_suite(suite_name, dest_dir, use_expected):
    t0 = time.time()
    c_files = sorted(glob.glob(os.path.join(dest_dir, "*.c")))
    tasks = [
        (f, dest_dir, (f + ".expected") if use_expected else None)
        for f in c_files
    ]
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as ex:
        results = list(ex.map(curate_one, tasks))

    passed = [r for r in results if r[1]]
    excluded = [r for r in results if not r[1]]
    excl_path = os.path.join(dest_dir, "excluded_non_standard.txt")
    with open(excl_path, "w", encoding="utf-8") as ef:
        ef.write(
            f"# Non-standard / UB / non-x86_64 / non-portable tests excluded from {suite_name}\n"
            f"# Validated against gcc -std=gnu99 -O0 -w -lm AND clang -std=gnu99 -O0 -w -fsanitize=undefined -fno-sanitize-recover=undefined -lm\n"
            f"# Active: {len(passed)} / {len(results)} | Excluded: {len(excluded)}\n"
        )
        for base, _, reason in excluded:
            ef.write(f"{base} # {reason}\n")

    dt = time.time() - t0
    print(f"  {suite_name}: {len(passed)} active, {len(excluded)} excluded (total {len(results)}) in {dt:.1f}s")


curate_suite("c-testsuite", ct_dest, use_expected=True)
curate_suite("gcc-torture", gt_dest, use_expected=False)
PYEOF

echo "[4/4] Done. Suites populated under ${CONF_DIR}."
