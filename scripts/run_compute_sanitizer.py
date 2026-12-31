#!/usr/bin/env python3
"""
CUDA compute-sanitizer Verification Harness for gpucc (Phase 3).

Critical gpucc caveats enforced by this harness:
  1. Always invokes standalone /root/gpucc/build/gpucc (NEVER gpucc-client) and
     explicitly unsets GPUCC_DAEMON / GPUCC_DAEMON_SOCK in env so CUDA kernels
     execute in-process under compute-sanitizer.
  2. Explicitly sets GPUCC_CLEAN_EXIT=1 in env so gpucc performs full CUDA
     runtime teardown instead of _exit(0) in wave_runner.cpp, allowing
     compute-sanitizer to flush its device memory ERROR SUMMARY.
  3. Enforces strict process-group SIGKILL timeouts (start_new_session=True + os.killpg).
  4. Supports --batch mode (multiple .c files in one `gpucc -c --outdir` invocation)
     so CUDA context initializes only once under compute-sanitizer (~10x faster).
  5. Passes `--error-exitcode 99` and parses `ERROR SUMMARY: <N> errors`.
"""

import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_GPUCC_BIN = REPO_ROOT / "build" / "gpucc"
DEFAULT_SANITIZER_BIN = Path("/usr/local/cuda/bin/compute-sanitizer")

ERROR_SUMMARY_RE = re.compile(
    r"(?:ERROR SUMMARY:\s*(\d+)\s+errors?|RACECHECK SUMMARY:\s*(\d+)\s+hazards?\s+displayed\s*\((\d+)\s+errors?,\s*(\d+)\s+warnings?\))"
)


def expand_inputs(raw_inputs: List[Path]) -> List[Path]:
    """Expand files and directories into a sorted list of .c files."""
    collected: List[Path] = []
    for item in raw_inputs:
        if item.is_dir():
            collected.extend(sorted(item.rglob("*.c")))
        elif item.is_file():
            collected.append(item)
        else:
            raise FileNotFoundError(f"Input path does not exist: {item}")
    return collected


def build_sanitizer_env() -> Dict[str, str]:
    """Prepare environment with GPUCC_CLEAN_EXIT=1 and daemon variables removed."""
    env = os.environ.copy()
    env.pop("GPUCC_DAEMON", None)
    env.pop("GPUCC_DAEMON_SOCK", None)
    env["GPUCC_CLEAN_EXIT"] = "1"
    return env


def run_with_timeout(
    cmd: List[str],
    timeout_sec: float,
    env: Dict[str, str],
) -> Tuple[int, str, str, bool, float]:
    t0 = time.monotonic()
    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        start_new_session=True,
        env=env,
    )
    timed_out = False
    try:
        out_b, err_b = proc.communicate(timeout=timeout_sec)
        rc = proc.returncode
    except subprocess.TimeoutExpired:
        timed_out = True
        try:
            os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
        except ProcessLookupError:
            pass
        try:
            out_b, err_b = proc.communicate(timeout=3.0)
        except subprocess.TimeoutExpired:
            out_b, err_b = b"", b""
        rc = 124
    elapsed = time.monotonic() - t0
    return (
        rc,
        out_b.decode("utf-8", errors="replace"),
        err_b.decode("utf-8", errors="replace"),
        timed_out,
        elapsed,
    )


def parse_error_summary(output: str) -> Tuple[Optional[int], Optional[str]]:
    """Extract ERROR SUMMARY or RACECHECK SUMMARY count and line from compute-sanitizer output."""
    matches = list(ERROR_SUMMARY_RE.finditer(output))
    if not matches:
        return None, None
    last = matches[-1]
    if last.group(1) is not None:
        return int(last.group(1)), last.group(0)
    # RACECHECK SUMMARY: group(2)=hazards, group(3)=errors, group(4)=warnings
    return int(last.group(2)), last.group(0)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Run NVIDIA compute-sanitizer against standalone gpucc."
    )
    parser.add_argument(
        "inputs",
        nargs="+",
        type=Path,
        help="Input .c files or directories containing .c files",
    )
    parser.add_argument(
        "--tool",
        choices=["memcheck", "initcheck", "racecheck", "synccheck"],
        default="memcheck",
        help="compute-sanitizer tool to run (default: memcheck)",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=45.0,
        help="Per-invocation timeout in seconds (default: 45.0)",
    )
    parser.add_argument(
        "--batch",
        action="store_true",
        help="Pass multiple .c files in a single `gpucc -c --outdir` invocation (10x faster CUDA init)",
    )
    parser.add_argument(
        "--batch-size",
        type=int,
        default=0,
        help="When --batch is set, split inputs into chunks of N files (0 = all in one batch)",
    )
    parser.add_argument(
        "--error-exitcode",
        type=int,
        default=99,
        help="Exit code returned by compute-sanitizer when device errors are found (default: 99)",
    )
    parser.add_argument(
        "--check-exit-code",
        choices=["no", "yes"],
        default="no",
        help=(
            "Pass --check-exit-code to compute-sanitizer (default: no, so negative/malformed "
            "tests where gpucc intentionally exits non-zero are not miscounted as CUDA errors)"
        ),
    )
    parser.add_argument(
        "--gpucc-bin",
        type=Path,
        default=DEFAULT_GPUCC_BIN,
        help=f"Path to standalone gpucc binary (default: {DEFAULT_GPUCC_BIN}; NEVER gpucc-client)",
    )
    parser.add_argument(
        "--sanitizer-bin",
        type=Path,
        default=DEFAULT_SANITIZER_BIN,
        help=f"Path to compute-sanitizer binary (default: {DEFAULT_SANITIZER_BIN})",
    )
    parser.add_argument(
        "--extra-gpucc-arg",
        action="append",
        default=[],
        help="Extra argument forwarded to gpucc (repeatable, e.g. --extra-gpucc-arg=--verify)",
    )
    parser.add_argument(
        "--extra-sanitizer-arg",
        action="append",
        default=[],
        help="Extra argument forwarded to compute-sanitizer (repeatable)",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print exact commands and env guarantees without executing gpucc",
    )
    parser.add_argument(
        "--json-out",
        type=Path,
        default=None,
        help="Write detailed JSON report to this path",
    )
    parser.add_argument(
        "--verbose",
        "-v",
        action="store_true",
        help="Print compute-sanitizer output for every invocation",
    )
    args = parser.parse_args()

    # Enforce Caveat #1: never allow gpucc-client
    if "gpucc-client" in args.gpucc_bin.name:
        print(
            f"ERROR: refusing to run compute-sanitizer on {args.gpucc_bin}: "
            "gpucc-client is a pure-C socket client that launches zero CUDA kernels! "
            "Use standalone /root/gpucc/build/gpucc instead.",
            file=sys.stderr,
        )
        return 2

    if not args.dry_run:
        if not args.sanitizer_bin.exists():
            print(f"ERROR: compute-sanitizer not found: {args.sanitizer_bin}", file=sys.stderr)
            return 2
        if not args.gpucc_bin.exists():
            print(f"ERROR: standalone gpucc binary not found: {args.gpucc_bin}", file=sys.stderr)
            return 2

    try:
        files = expand_inputs(args.inputs)
    except FileNotFoundError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    if not files:
        print("ERROR: no .c files found in given inputs", file=sys.stderr)
        return 2

    # Group into batches
    if args.batch:
        chunk = args.batch_size if args.batch_size > 0 else len(files)
        batches = [files[i : i + chunk] for i in range(0, len(files), chunk)]
    else:
        batches = [[f] for f in files]

    env = build_sanitizer_env()
    tmp_dir = Path(tempfile.mkdtemp(prefix="gpucc_phase3_csan_"))
    t_start = time.monotonic()

    results: List[Dict[str, object]] = []
    total_sanitizer_errors = 0
    total_timeouts = 0
    total_missing_summary = 0

    try:
        for b_idx, batch_files in enumerate(batches):
            out_dir = tmp_dir / f"batch_{b_idx:04d}"
            out_dir.mkdir(parents=True, exist_ok=True)

            san_cmd = [
                str(args.sanitizer_bin),
                "--tool",
                args.tool,
                "--error-exitcode",
                str(args.error_exitcode),
                "--check-exit-code",
                args.check_exit_code,
            ]
            san_cmd.extend(args.extra_sanitizer_arg)

            gpucc_cmd = [str(args.gpucc_bin), "-c"]
            if len(batch_files) == 1 and not args.batch:
                gpucc_cmd.extend(["-o", str(out_dir / f"{batch_files[0].stem}.o")])
            else:
                gpucc_cmd.extend(["--outdir", str(out_dir)])
            gpucc_cmd.extend(args.extra_gpucc_arg)
            gpucc_cmd.extend(str(f) for f in batch_files)

            full_cmd = san_cmd + gpucc_cmd

            if args.dry_run:
                print(
                    f"[DRY-RUN batch {b_idx + 1}/{len(batches)}] "
                    f"env: GPUCC_CLEAN_EXIT={env.get('GPUCC_CLEAN_EXIT')} "
                    f"GPUCC_DAEMON={env.get('GPUCC_DAEMON', '<UNSET>')}"
                )
                print("  cmd:", " ".join(full_cmd))
                results.append(
                    {
                        "batch_index": b_idx,
                        "files": [str(f) for f in batch_files],
                        "command": full_cmd,
                        "dry_run": True,
                        "status": "DRY_RUN",
                    }
                )
                continue

            rc, stdout, stderr, timed_out, elapsed = run_with_timeout(
                full_cmd, args.timeout, env=env
            )
            combined = stdout + "\n" + stderr
            err_count, summary_line = parse_error_summary(combined)

            if timed_out:
                status = "TIMEOUT"
                total_timeouts += 1
            elif rc == args.error_exitcode or (err_count is not None and err_count > 0):
                status = "SANITIZER_ERROR"
                total_sanitizer_errors += err_count if (err_count is not None and err_count > 0) else 1
            elif err_count is None:
                status = "NO_SUMMARY"
                total_missing_summary += 1
            else:
                status = "CLEAN"

            rec = {
                "batch_index": b_idx,
                "file_count": len(batch_files),
                "files": [str(f) for f in batch_files],
                "status": status,
                "returncode": rc,
                "timed_out": timed_out,
                "error_summary_count": err_count,
                "summary_line": summary_line,
                "duration_sec": round(elapsed, 4),
                "output_excerpt": combined.strip()[:4000] if status != "CLEAN" or args.verbose else "",
            }
            results.append(rec)

            label = batch_files[0].name if len(batch_files) == 1 else f"batch_{b_idx} ({len(batch_files)} files)"
            print(
                f"[{status:15s}] {label} | rc={rc} | "
                f"summary={summary_line or 'MISSING'} | {elapsed:.2f}s"
            )
            if args.verbose or status in ("SANITIZER_ERROR", "TIMEOUT", "NO_SUMMARY"):
                for line in combined.strip().splitlines()[:25]:
                    print(f"    {line}")
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)

    total_time = time.monotonic() - t_start

    print("\n=== compute-sanitizer Summary ===")
    print(
        f"Tool: {args.tool} | gpucc: {args.gpucc_bin} | "
        f"Files: {len(files)} | Batches: {len(batches)} | Time: {total_time:.2f}s"
    )
    if args.dry_run:
        print("Mode: DRY-RUN (no CUDA kernels executed)")
    else:
        print(
            f"Sanitizer errors: {total_sanitizer_errors} | "
            f"Timeouts: {total_timeouts} | Missing summaries: {total_missing_summary}"
        )

    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "tool": args.tool,
            "sanitizer_bin": str(args.sanitizer_bin),
            "gpucc_bin": str(args.gpucc_bin),
            "batch_mode": args.batch,
            "check_exit_code": args.check_exit_code,
            "error_exitcode": args.error_exitcode,
            "env_guarantees": {
                "GPUCC_CLEAN_EXIT": "1",
                "GPUCC_DAEMON": None,
            },
            "total_files": len(files),
            "total_batches": len(batches),
            "duration_sec": round(total_time, 4),
            "total_sanitizer_errors": total_sanitizer_errors,
            "total_timeouts": total_timeouts,
            "total_missing_summary": total_missing_summary,
            "dry_run": args.dry_run,
            "results": results,
        }
        args.json_out.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
        print(f"Wrote JSON report to {args.json_out}")

    if args.dry_run:
        return 0
    return 0 if (total_sanitizer_errors == 0 and total_timeouts == 0 and total_missing_summary == 0) else 1


if __name__ == "__main__":
    sys.exit(main())
