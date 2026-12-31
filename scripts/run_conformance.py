#!/usr/bin/env python3
"""
C11 / C17 / C23 Conformance & General Conformance Test Runner for gpucc
(validated against gcc and clang golden references).

Supports per-test directives at the top of each .c file:
  // FLAGS: <space-separated compiler flags>   (default: -std=c17)
  // EXTRA_SOURCES: <relative helper .c files> (compiled & linked with the test)

Usage:
  python3 scripts/run_conformance.py --compiler gcc --suite c11-c23
  python3 scripts/run_conformance.py --compiler clang --suite c11-c23
  python3 scripts/run_conformance.py --compiler gpucc-client --suite c11-c23 --verify
  python3 scripts/run_conformance.py --compiler gcc --suite all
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
import subprocess
import sys
import tempfile
import threading
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent
TESTS_DIR = REPO_ROOT / "tests"
C11_C23_DIR = TESTS_DIR / "c11_c23"

DEFAULT_BINS = {
    "gcc": "gcc",
    "clang": "clang",
    "gpucc": str(REPO_ROOT / "build" / "gpucc"),
    "gpucc-client": str(REPO_ROOT / "build" / "gpucc-client"),
}

FLAGS_RE = re.compile(r"^\s*//\s*FLAGS:\s*(.+?)\s*$")
EXTRA_SOURCES_RE = re.compile(r"^\s*//\s*EXTRA_SOURCES:\s*(.+?)\s*$")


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
    t0 = time.monotonic()
    try:
        proc = subprocess.Popen(
            list(cmd),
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


def is_gpucc(compiler: str) -> bool:
    return compiler in ("gpucc", "gpucc-client")


def format_signal_name(returncode: int) -> str:
    sig = -returncode
    try:
        return signal.Signals(sig).name
    except ValueError:
        return f"SIG{sig}"


def classify_compile_failure(
    returncode: int, stdout: bytes, stderr: bytes, verify: bool
) -> Tuple[str, str]:
    combined = (stderr + b"\n" + stdout).decode("utf-8", "replace")
    low = combined.lower()
    err_line = first_err_line(stderr or stdout)
    if verify and (
        "verify" in low
        or "ir_verify" in low
        or "elf_verify" in low
        or "unmatched_braces" in low
        or "verification failed" in low
    ):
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


@dataclass
class ConformanceCase:
    suite: str
    rel_path: str
    src_path: Path
    flags: List[str] = field(default_factory=list)
    extra_sources: List[Path] = field(default_factory=list)
    include_dirs: List[Path] = field(default_factory=list)

    @property
    def test_id(self) -> str:
        return f"{self.suite}/{self.rel_path}"


@dataclass
class TestResult:
    test_id: str
    suite: str
    status: str  # PASS, FAIL, XFAIL, XPASS, TIMEOUT
    category: str = ""
    reason: str = ""
    elapsed_s: float = 0.0


def parse_test_directives(src_path: Path) -> Tuple[List[str], List[Path]]:
    """Parse optional top-of-file // FLAGS: and // EXTRA_SOURCES: directives."""
    flags: List[str] = []
    extra_sources: List[Path] = []
    has_flags = False

    with open(src_path, "r", encoding="utf-8", errors="replace") as f:
        for idx, line in enumerate(f):
            if idx >= 20:
                break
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

    if not has_flags:
        flags = ["-std=c17"]
    elif not any(f.startswith("-std=") for f in flags):
        flags = ["-std=c17"] + flags

    return flags, extra_sources


def discover_c11_c23() -> List[ConformanceCase]:
    if not C11_C23_DIR.is_dir():
        return []
    cases: List[ConformanceCase] = []
    for src in sorted(C11_C23_DIR.rglob("*.c")):
        rel_parts = src.relative_to(C11_C23_DIR).parts
        if "helpers" in rel_parts or src.name.endswith("_helper.c"):
            continue
        flags, extra_sources = parse_test_directives(src)
        rel = src.relative_to(C11_C23_DIR).as_posix()
        cases.append(
            ConformanceCase(
                suite="c11-c23",
                rel_path=rel,
                src_path=src,
                flags=flags,
                extra_sources=extra_sources,
                include_dirs=[src.parent, C11_C23_DIR],
            )
        )
    return cases


def load_xfail_manifest(path: Optional[str]) -> Dict[str, str]:
    xfails: Dict[str, str] = {}
    if not path:
        return xfails
    p = Path(path)
    if not p.exists():
        return xfails
    with open(p, "r", encoding="utf-8") as f:
        for line in f:
            raw = line.strip()
            if not raw or raw.startswith("#"):
                continue
            if "#" in raw:
                tid, reason = raw.split("#", 1)
                xfails[tid.strip()] = reason.strip()
            else:
                xfails[raw] = "XFAIL"
    return xfails


class DaemonPool:
    """Manages gpucc-client daemon sockets (VRAM-safe) and caps concurrent cold gpucc jobs."""

    def __init__(self, compiler: str, compiler_bin: str, jobs: int, num_daemons: int = 1):
        self.compiler = compiler
        self.compiler_bin = compiler_bin
        self.enabled = compiler == "gpucc-client"
        self.sockets: List[str] = []
        self.pool: "queue.Queue[Optional[str]]" = queue.Queue()
        self._used_sockets: set = set()
        self._lock = threading.Lock()
        pid = os.getpid()
        if self.enabled:
            nd = max(1, min(num_daemons, jobs))
            for wid in range(nd):
                sock = f"/tmp/gpucc_conf_{pid}_{wid}.sock"
                self.sockets.append(sock)
                self.pool.put(sock)
        elif compiler == "gpucc":
            nd = max(1, min(num_daemons, jobs))
            for _ in range(nd):
                self.pool.put(None)
        else:
            for _ in range(jobs):
                self.pool.put(None)

    def prewarm(self) -> None:
        if not self.enabled:
            return
        with tempfile.TemporaryDirectory(prefix="gpucc_conf_warm_") as td:
            warm_c = os.path.join(td, "warm.c")
            with open(warm_c, "w", encoding="utf-8") as f:
                f.write("int main(void) { return 0; }\n")
            for sock in self.sockets:
                with self._lock:
                    self._used_sockets.add(sock)
                run_proc(
                    [self.compiler_bin, "--daemon-sock", sock, "--timeout-ms", "25000", "-E", warm_c],
                    timeout=30.0,
                )

    def reset_socket(self, sock: Optional[str]) -> None:
        if not self.enabled or not sock:
            return
        try:
            run_proc([self.compiler_bin, "--daemon-stop", "--daemon-sock", sock], timeout=3.0)
        except Exception:
            pass

    def acquire(self) -> Optional[str]:
        sock = self.pool.get()
        if sock:
            with self._lock:
                self._used_sockets.add(sock)
        return sock

    def release(self, sock: Optional[str]) -> None:
        self.pool.put(sock)

    def shutdown_all(self) -> None:
        if not self.enabled:
            return
        with self._lock:
            to_stop = list(self._used_sockets)
        for sock in to_stop:
            try:
                run_proc([self.compiler_bin, "--daemon-stop", "--daemon-sock", sock], timeout=5.0)
            except Exception:
                pass
            try:
                if os.path.exists(sock):
                    os.unlink(sock)
            except OSError:
                pass


def compiler_supports_std_c23(compiler: str, compiler_bin: str) -> bool:
    """Return True if compiler accepts -std=c23 directly (GCC 13 only accepts -std=c2x)."""
    if compiler != "gcc":
        return True
    res = run_proc([compiler_bin, "-std=c23", "-x", "c", "-E", "/dev/null"], timeout=5.0)
    return res.returncode == 0


def build_compile_cmd(
    compiler: str,
    compiler_bin: str,
    sources: Sequence[Path],
    out_path: str,
    include_dirs: Sequence[Path],
    flags: Sequence[str],
    verify: bool = False,
    timeout_ms: int = 10000,
    daemon_sock: Optional[str] = None,
    map_c23_to_c2x: bool = False,
) -> List[str]:
    cmd: List[str] = [compiler_bin]
    eff_flags: List[str] = []
    for f in flags:
        if map_c23_to_c2x and f == "-std=c23":
            eff_flags.append("-std=c2x")
        elif map_c23_to_c2x and f == "-std=gnu23":
            eff_flags.append("-std=gnu2x")
        else:
            eff_flags.append(f)
    has_pthread = "-pthread" in eff_flags or "-lpthread" in eff_flags

    if is_gpucc(compiler):
        if compiler == "gpucc-client" and daemon_sock:
            cmd.extend(["--daemon-sock", daemon_sock])
        cmd.extend(["--timeout-ms", str(timeout_ms)])
        if verify:
            cmd.append("--verify")
        for inc in include_dirs:
            cmd.append(f"-I{inc}")
        cmd.extend(eff_flags)
        for src in sources:
            cmd.append(str(src))
        if has_pthread and "-pthread" not in cmd:
            cmd.append("-pthread")
        cmd.append("-lm")
        cmd.extend(["-o", out_path])
    else:
        if not any(f.startswith("-O") for f in eff_flags):
            cmd.append("-O0")
        for inc in include_dirs:
            cmd.append(f"-I{inc}")
        cmd.extend(eff_flags)
        for src in sources:
            cmd.append(str(src))
        if has_pthread:
            cmd.append("-pthread")
        cmd.append("-lm")
        cmd.extend(["-o", out_path])
    return cmd


def execute_case(
    tc: ConformanceCase,
    compiler: str,
    compiler_bin: str,
    compile_timeout: float,
    exec_timeout: float,
    verify: bool,
    daemon_pool: Optional[DaemonPool] = None,
    map_c23_to_c2x: bool = False,
) -> Tuple[str, str, str, float]:
    t0 = time.monotonic()
    timeout_ms = max(1000, int(max(1.0, compile_timeout - 3.0) * 1000))
    all_sources = [tc.src_path] + list(tc.extra_sources)

    for src in all_sources:
        if not src.exists():
            return "FAIL", "MISSING_SOURCE", f"missing source file: {src}", time.monotonic() - t0

    with tempfile.TemporaryDirectory(prefix="gpucc_c11_c23_") as td:
        out_bin = os.path.join(td, "test.out")
        run_dir = os.path.join(td, "run")
        os.makedirs(run_dir, exist_ok=True)

        sock = daemon_pool.acquire() if daemon_pool is not None else None
        try:
            env = os.environ.copy()
            env["LC_ALL"] = "C"
            if is_gpucc(compiler):
                env["GPUCC_TIMEOUT_MS"] = str(timeout_ms)
                if sock:
                    env["GPUCC_DAEMON_SOCK"] = sock
            cmd = build_compile_cmd(
                compiler=compiler,
                compiler_bin=compiler_bin,
                sources=all_sources,
                out_path=out_bin,
                include_dirs=tc.include_dirs,
                flags=tc.flags,
                verify=verify,
                timeout_ms=timeout_ms,
                daemon_sock=sock,
                map_c23_to_c2x=map_c23_to_c2x,
            )
            cr = run_proc(cmd, timeout=compile_timeout, env=env)
            if (cr.timed_out or (is_gpucc(compiler) and cr.returncode == 124)) and daemon_pool is not None:
                daemon_pool.reset_socket(sock)
        finally:
            if daemon_pool is not None:
                daemon_pool.release(sock)

        if cr.timed_out or (is_gpucc(compiler) and cr.returncode == 124):
            return "TIMEOUT", "TIMEOUT", "compile timeout", time.monotonic() - t0
        if cr.returncode != 0:
            cat, msg = classify_compile_failure(cr.returncode, cr.stdout, cr.stderr, verify)
            return "FAIL", cat, msg, time.monotonic() - t0
        if not os.path.exists(out_bin):
            return "FAIL", "COMPILE_FAIL", "compiler exited 0 but produced no output binary", time.monotonic() - t0

        rr = run_proc([out_bin], timeout=exec_timeout, cwd=run_dir)
        if rr.timed_out:
            return "TIMEOUT", "TIMEOUT", "execution timeout", time.monotonic() - t0
        if rr.returncode < 0:
            return (
                "FAIL",
                "RUNTIME_CRASH",
                f"killed by {format_signal_name(rr.returncode)} (exit {rr.returncode})",
                time.monotonic() - t0,
            )
        if rr.returncode != 0:
            detail = first_err_line(rr.stderr or rr.stdout)
            extra = f": {detail}" if detail else ""
            return "FAIL", "RUNTIME_FAIL", f"exit code {rr.returncode}{extra}", time.monotonic() - t0

        return "PASS", "", "", time.monotonic() - t0


def run_c11_c23_suite(args: argparse.Namespace, compiler_bin: str, jobs: int) -> Tuple[int, Dict[str, object]]:
    cases = discover_c11_c23()
    if args.filter:
        fre = re.compile(args.filter)
        cases = [c for c in cases if fre.search(c.test_id)]
    if args.limit is not None:
        cases = cases[: args.limit]

    if not cases:
        print("No tests discovered for suite 'c11-c23'.", file=sys.stderr)
        return 2, {}

    xfails = load_xfail_manifest(args.xfail)
    map_c23_to_c2x = not compiler_supports_std_c23(args.compiler, compiler_bin)
    t_start = time.monotonic()
    daemon_pool = DaemonPool(args.compiler, compiler_bin, jobs, num_daemons=args.daemons)

    def worker(tc: ConformanceCase) -> TestResult:
        raw_status, cat, reason, dt = execute_case(
            tc=tc,
            compiler=args.compiler,
            compiler_bin=compiler_bin,
            compile_timeout=args.compile_timeout,
            exec_timeout=args.exec_timeout,
            verify=args.verify,
            daemon_pool=daemon_pool,
            map_c23_to_c2x=map_c23_to_c2x,
        )
        in_xfail = tc.test_id in xfails
        if raw_status == "PASS":
            status = "XPASS" if in_xfail else "PASS"
        elif raw_status in ("FAIL", "TIMEOUT"):
            status = "XFAIL" if in_xfail else raw_status
        else:
            status = raw_status
        return TestResult(tc.test_id, tc.suite, status, cat, reason, dt)

    try:
        daemon_pool.prewarm()
        with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as ex:
            results = list(ex.map(worker, cases))
    finally:
        daemon_pool.shutdown_all()

    wall_s = time.monotonic() - t_start
    results.sort(key=lambda r: r.test_id)

    counts = {"PASS": 0, "XFAIL": 0, "FAIL": 0, "XPASS": 0, "TIMEOUT": 0}
    categories: Dict[str, int] = {}
    for r in results:
        counts[r.status] = counts.get(r.status, 0) + 1
        if r.category:
            categories[r.category] = categories.get(r.category, 0) + 1
        if args.verbose or r.status in ("FAIL", "TIMEOUT", "XPASS"):
            line = f"[{r.status:7s}] {r.test_id} ({r.elapsed_s:.3f}s)"
            if r.reason:
                line += f" — {r.reason}"
            print(line)

    print("\n=== C11/C17/C23 Conformance Summary ===")
    print(
        f"Compiler: {args.compiler} ({compiler_bin}) | Suite: c11-c23 | "
        f"Tests: {len(results)} | Time: {wall_s:.2f}s"
    )
    print(
        f"PASS: {counts['PASS']}  XFAIL: {counts['XFAIL']}  FAIL: {counts['FAIL']}  "
        f"XPASS: {counts['XPASS']}  TIMEOUT: {counts['TIMEOUT']}"
    )
    if categories:
        cat_str = ", ".join(f"{k}={v}" for k, v in sorted(categories.items()))
        print(f"Failure Categories: {cat_str}")

    if args.write_xfail:
        to_xfail = [r for r in results if r.status in ("FAIL", "XFAIL", "TIMEOUT")]
        p = Path(args.write_xfail)
        p.parent.mkdir(parents=True, exist_ok=True)
        with open(p, "w", encoding="utf-8") as f:
            f.write(f"# Auto-generated xfail manifest for {args.compiler} (suite=c11-c23)\n")
            for r in to_xfail:
                f.write(f"{r.test_id} # {r.category}: {r.reason}\n")
        print(f"Wrote {len(to_xfail)} xfail entries to {p}")

    report: Dict[str, object] = {
        "compiler": args.compiler,
        "compiler_bin": compiler_bin,
        "suite": "c11-c23",
        "total": len(results),
        "duration_sec": round(wall_s, 4),
        "counts": counts,
        "categories": categories,
        "results": [
            {
                "test_id": r.test_id,
                "status": r.status,
                "category": r.category,
                "reason": r.reason,
                "elapsed_s": round(r.elapsed_s, 4),
            }
            for r in results
        ],
    }

    rc = 0 if (counts["FAIL"] == 0 and counts["TIMEOUT"] == 0) else 1
    return rc, report


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="C11/C17/C23 and full conformance test runner for gpucc, gcc, and clang."
    )
    parser.add_argument(
        "--compiler",
        choices=["gcc", "clang", "gpucc", "gpucc-client"],
        default="gpucc",
        help="Compiler under test (default: gpucc)",
    )
    parser.add_argument("--compiler-bin", default=None, help="Override compiler binary path")
    parser.add_argument(
        "--suite",
        choices=["c11-c23", "all", "smoke", "c-testsuite", "gcc-torture", "preprocessor", "snapshots", "existing"],
        default="c11-c23",
        help="Test suite to run (default: c11-c23)",
    )
    parser.add_argument(
        "--jobs",
        "-j",
        type=int,
        default=None,
        help="Parallel worker count (default: 32 for gcc/clang, 4 for gpucc/gpucc-client)",
    )
    parser.add_argument(
        "--daemons",
        type=int,
        default=1,
        help="Max concurrent GPU daemons / GPU compiles for gpucc (default: 1)",
    )
    parser.add_argument("--limit", type=int, default=None, help="Limit total number of tests")
    parser.add_argument("--filter", default=None, help="Regex filter on test ID")
    parser.add_argument("--compile-timeout", type=float, default=15.0, help="Compile timeout (s)")
    parser.add_argument("--exec-timeout", type=float, default=10.0, help="Execution timeout (s)")
    parser.add_argument("--verify", action="store_true", help="Pass --verify to gpucc/gpucc-client")
    parser.add_argument("--xfail", default=None, help="Path to XFAIL manifest")
    parser.add_argument("--write-xfail", default=None, help="Write failing tests to XFAIL manifest")
    parser.add_argument("--json-out", default=None, help="Write JSON report to path")
    parser.add_argument("--verbose", "-v", action="store_true", help="Verbose per-test output")

    args = parser.parse_args(argv)
    compiler_bin = args.compiler_bin or DEFAULT_BINS[args.compiler]
    jobs = args.jobs if args.jobs is not None else (4 if is_gpucc(args.compiler) else 32)
    jobs = max(1, jobs)

    if "/" in compiler_bin:
        if not os.path.isfile(compiler_bin) or not os.access(compiler_bin, os.X_OK):
            print(f"ERROR: compiler binary not found or not executable: {compiler_bin}", file=sys.stderr)
            return 2
    else:
        if shutil.which(compiler_bin) is None:
            print(f"ERROR: compiler binary not found in PATH: {compiler_bin}", file=sys.stderr)
            return 2

    overall_rc = 0
    report: Dict[str, object] = {}

    if args.suite in ("c11-c23", "all"):
        rc_c11, rep_c11 = run_c11_c23_suite(args, compiler_bin, jobs)
        if rc_c11 != 0:
            overall_rc = rc_c11
        report["c11-c23"] = rep_c11

    if args.suite != "c11-c23":
        # Delegate legacy suites (or remainder of --suite all) to scripts/run_tests.py
        run_tests_py = REPO_ROOT / "scripts" / "run_tests.py"
        sub_cmd = [
            sys.executable,
            str(run_tests_py),
            "--compiler",
            args.compiler,
            "--suite",
            args.suite,
            "--jobs",
            str(jobs),
            "--daemons",
            str(args.daemons),
            "--compile-timeout",
            str(args.compile_timeout),
            "--exec-timeout",
            str(args.exec_timeout),
        ]
        if args.compiler_bin:
            sub_cmd.extend(["--compiler-bin", args.compiler_bin])
        if args.verify:
            sub_cmd.append("--verify")
        if args.filter:
            sub_cmd.extend(["--filter", args.filter])
        if args.limit is not None:
            sub_cmd.extend(["--limit", str(args.limit)])
        if args.xfail:
            sub_cmd.extend(["--xfail", args.xfail])
        if args.verbose:
            sub_cmd.append("--verbose")
        sub_rc = subprocess.call(sub_cmd)
        if sub_rc != 0 and overall_rc == 0:
            overall_rc = sub_rc

    if args.json_out:
        p = Path(args.json_out)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    return overall_rc


if __name__ == "__main__":
    sys.exit(main())
