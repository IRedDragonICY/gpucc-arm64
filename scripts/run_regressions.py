#!/usr/bin/env python3
"""
Regression test runner for tests/regressions/*.c (single-TU Csmith/literal
reproducers and bidirectional gcc <-> gpucc Cross-ABI reproducers).
"""
import argparse
import glob
import os
import shutil
import signal
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REG_DIR = os.path.join(ROOT, "tests", "regressions")


def run_cmd(cmd, cwd=None, timeout=20):
    p = subprocess.Popen(
        cmd,
        cwd=cwd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        start_new_session=True,
    )
    try:
        out, err = p.communicate(timeout=timeout)
        return p.returncode, out, err
    except subprocess.TimeoutExpired:
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except OSError:
            pass
        p.communicate()
        raise RuntimeError(f"Command timed out after {timeout}s: {' '.join(cmd)}")


def find_csmith_inc():
    for d in ("/usr/include/csmith", "/usr/local/include/csmith"):
        if os.path.isfile(os.path.join(d, "csmith.h")):
            return d
    matches = sorted(glob.glob("/usr/include/csmith*"))
    return matches[0] if matches else "/usr/include/csmith"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--gpucc", default=os.path.join(ROOT, "build", "gpucc"))
    ap.add_argument("--gpucc-client", default=os.path.join(ROOT, "build", "gpucc-client"))
    args = ap.parse_args()

    sock = f"/tmp/gpucc_regressions_{os.getpid()}.sock"
    csmith_inc = find_csmith_inc()
    files = sorted(glob.glob(os.path.join(REG_DIR, "*.c")))
    if not files:
        print("No regression files found in", REG_DIR, file=sys.stderr)
        return 1

    passed = 0
    failed = 0
    td = tempfile.mkdtemp(prefix="gpucc_reg_")
    try:
        for path in files:
            name = os.path.basename(path)
            src = open(path, errors="ignore").read()
            inc_flags = [f"-I{csmith_inc}"] if "csmith.h" in src else []
            is_dual_abi = ("defined(CALLER)" in src and "defined(CALLEE)" in src)

            if is_dual_abi:
                # Direction A: gcc caller -> gpucc callee
                rc1, _, e1 = run_cmd(["gcc", "-std=c99", "-O2", "-DCALLER", "-c", path, "-o", f"{td}/caller_a.o"], cwd=td)
                rc2, _, e2 = run_cmd([args.gpucc_client, "--daemon-sock", sock, "--verify", "-DCALLEE", "-c", path, "-o", f"{td}/callee_a.o"], cwd=td)
                rc3, _, e3 = run_cmd(["gcc", f"{td}/caller_a.o", f"{td}/callee_a.o", "-lm", "-o", f"{td}/dir_a"], cwd=td)
                if rc1 or rc2 or rc3:
                    print(f"[FAIL] {name} (Dir A compile/link): {e1}{e2}{e3}")
                    failed += 1
                    continue
                rca, outa, erra = run_cmd([f"{td}/dir_a"], cwd=td, timeout=5)
                if rca != 0:
                    print(f"[FAIL] {name} (Dir A run rc={rca}): {outa}{erra}")
                    failed += 1
                    continue

                # Direction B: gpucc caller -> gcc callee
                rc1, _, e1 = run_cmd([args.gpucc_client, "--daemon-sock", sock, "--verify", "-DCALLER", "-c", path, "-o", f"{td}/caller_b.o"], cwd=td)
                rc2, _, e2 = run_cmd(["gcc", "-std=c99", "-O2", "-DCALLEE", "-c", path, "-o", f"{td}/callee_b.o"], cwd=td)
                rc3, _, e3 = run_cmd(["gcc", f"{td}/caller_b.o", f"{td}/callee_b.o", "-lm", "-o", f"{td}/dir_b"], cwd=td)
                if rc1 or rc2 or rc3:
                    print(f"[FAIL] {name} (Dir B compile/link): {e1}{e2}{e3}")
                    failed += 1
                    continue
                rcb, outb, errb = run_cmd([f"{td}/dir_b"], cwd=td, timeout=5)
                if rcb != 0:
                    print(f"[FAIL] {name} (Dir B run rc={rcb}): {outb}{errb}")
                    failed += 1
                    continue
                print(f"[PASS] {name} (bidirectional gcc <-> gpucc)")
                passed += 1
            else:
                # Differential vs gcc -std=c99 -O2
                rcg, _, eg = run_cmd(["gcc", "-std=c99", "-O2", "-w"] + inc_flags + [path, "-lm", "-o", f"{td}/ref"], cwd=td)
                if rcg != 0:
                    print(f"[FAIL] {name} (gcc ref compile): {eg}")
                    failed += 1
                    continue
                rc_ref, out_ref, _ = run_cmd([f"{td}/ref"], cwd=td, timeout=5)

                rcu, _, eu = run_cmd(
                    [args.gpucc_client, "--daemon-sock", sock, "--verify"] + inc_flags + [path, "-lm", "-o", f"{td}/dut"],
                    cwd=td,
                )
                if rcu != 0:
                    print(f"[FAIL] {name} (gpucc compile): {eu}")
                    failed += 1
                    continue
                rc_dut, out_dut, err_dut = run_cmd([f"{td}/dut"], cwd=td, timeout=5)
                if rc_dut != rc_ref or out_dut != out_ref:
                    print(f"[FAIL] {name}: ref(rc={rc_ref}, out={out_ref!r}) != gpucc(rc={rc_dut}, out={out_dut!r}, err={err_dut!r})")
                    failed += 1
                    continue
                print(f"[PASS] {name} (out={out_dut.strip()!r})")
                passed += 1
    finally:
        subprocess.run([args.gpucc_client, "--daemon-stop", "--daemon-sock", sock], capture_output=True)
        shutil.rmtree(td, ignore_errors=True)

    print(f"REGRESSIONS SUMMARY: {passed} PASSED, {failed} FAILED")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
