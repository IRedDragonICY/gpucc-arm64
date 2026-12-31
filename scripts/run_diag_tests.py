#!/usr/bin/env python3
"""
Negative C99 Diagnostic Test Suite Runner for gpucc (Stage 3).

Supports gcc, clang, gpucc, and gpucc-client with:
  - --level reject:     compiler exits non-zero without crashing or timing out
  - --level diagnostic: reject + structured <file>:<line>[:<col>]: error: verification
  - --check-valid-guards: compile positive guard tests and verify exit code 0 (zero false positives)
  - --batch-check:      compile multi-TU [valid_guard.c, negative_test.c] batches

Inline annotation syntax (Clang -verify style, extended with file & column checks):
  // expected-error {{regex}}
  // expected-error@<line_spec> {{regex}}
  // expected-error@:<col_spec> {{regex}}
  // expected-error@<line_spec>:<col_spec> {{regex}}
  // expected-error@<file_suffix>:<line_spec> {{regex}}
  // expected-error@<file_suffix>:<line_spec>:<col_spec> {{regex}}

Where:
  <line_spec> := [+-]?<int> ( '|' [+-]?<int> )*
  <col_spec>  := <int> ('-' <int>)? ( '|' <int> ('-' <int>)? )*
  // FLAGS: <extra compiler flags>  (used by valid_guards or custom-flag tests)
"""

import argparse
import concurrent.futures
import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_TEST_DIR = REPO_ROOT / "tests" / "diagnostics"

EXCLUDED_DIRS = {"malformed_findings", "valid_guards", "inc"}

ANNOTATION_RE = re.compile(
    r"//\s*expected-error(?:@(\S+))?\s*\{\{(.*?)\}\}"
)
CATEGORY_RE = re.compile(r"//\s*CATEGORY:\s*([A-Za-z0-9_/-]+)")
FLAGS_RE = re.compile(r"//\s*FLAGS:\s*(.+)")

LINE_SPEC_RE = re.compile(r"^[+-]?\d+(?:\|[+-]?\d+)*$")
COL_SPEC_RE = re.compile(r"^\d+(?:-\d+)?(?:\|\d+(?:-\d+)?)*$")

ANSI_RE = re.compile(r"\x1b\[[0-9;]*m")

# Structured compiler diagnostic line:
#   <file>:<line>:<col>: (fatal )?error: <message>
#   <file>:<line>: (fatal )?error: <message>
DIAG_LINE_RE = re.compile(
    r"^(.+?):(\d+)(?::(\d+))?:\s*(?:fatal\s+)?error:\s*(.*)$"
)

CRASH_MARKERS = (
    "[CUDA ERROR]",
    "[GPUCC_DAEMON_FATAL]",
    "AddressSanitizer",
    "UndefinedBehaviorSanitizer",
    "ThreadSanitizer",
    "LeakSanitizer",
    "Segmentation fault",
    "terminate called",
    "double free",
    "corrupted size vs.",
    "illegal memory access",
    "an illegal instruction was encountered",
    "cudaErrorIllegalAddress",
    "cudaErrorAssert",
    "cudaErrorLaunchFailure",
    "INTERNAL COMPILER ERROR",
    "internal compiler error",
    "PLEASE submit a bug report",
)

CRASH_EXIT_CODES = {132, 134, 135, 136, 139}


@dataclass(frozen=True)
class Diagnostic:
    file: str
    line: int
    col: Optional[int]
    message: str


@dataclass(frozen=True)
class Expectation:
    file_suffix: Optional[str]
    lines: List[int]
    col_ranges: Optional[List[Tuple[int, int]]]
    col_raw: Optional[str]
    pattern: str
    exact_line: bool
    source_line: int


def parse_line_spec(spec: str, lineno: int) -> List[int]:
    lines: List[int] = []
    for part in spec.split("|"):
        if part.startswith("+"):
            lines.append(lineno + int(part[1:]))
        elif part.startswith("-"):
            lines.append(lineno - int(part[1:]))
        else:
            lines.append(int(part))
    return lines


def parse_col_spec(spec: str) -> List[Tuple[int, int]]:
    ranges: List[Tuple[int, int]] = []
    for part in spec.split("|"):
        if "-" in part:
            lo_s, hi_s = part.split("-", 1)
            lo, hi = int(lo_s), int(hi_s)
            if lo > hi:
                lo, hi = hi, lo
            ranges.append((lo, hi))
        else:
            val = int(part)
            ranges.append((val, val))
    return ranges


def parse_location_spec(
    loc_spec: Optional[str], lineno: int, src_path: Path
) -> Tuple[Optional[str], List[int], Optional[List[Tuple[int, int]]], Optional[str], bool]:
    """Parse @<spec> into (file_suffix, lines, col_ranges, col_raw, exact_line)."""
    if not loc_spec:
        return None, [lineno], None, None, False

    if ":" not in loc_spec:
        if not LINE_SPEC_RE.match(loc_spec):
            raise ValueError(
                f"{src_path}:{lineno}: invalid line spec '@{loc_spec}'"
            )
        return None, parse_line_spec(loc_spec, lineno), None, None, False

    parts = loc_spec.split(":")
    if len(parts) == 2:
        lhs, rhs = parts
        if lhs == "":
            # @:<col_spec> (current line + exact column)
            if not COL_SPEC_RE.match(rhs):
                raise ValueError(
                    f"{src_path}:{lineno}: invalid col spec '@{loc_spec}'"
                )
            return None, [lineno], parse_col_spec(rhs), rhs, True
        if LINE_SPEC_RE.match(lhs) and COL_SPEC_RE.match(rhs):
            # @<line_spec>:<col_spec>
            return (
                None,
                parse_line_spec(lhs, lineno),
                parse_col_spec(rhs),
                rhs,
                True,
            )
        # @<file_suffix>:<line_spec>
        if not LINE_SPEC_RE.match(rhs):
            raise ValueError(
                f"{src_path}:{lineno}: invalid file:line spec '@{loc_spec}'"
            )
        return lhs, parse_line_spec(rhs, lineno), None, None, True

    if len(parts) == 3:
        f_suf, l_spec, c_spec = parts
        if not f_suf or not LINE_SPEC_RE.match(l_spec) or not COL_SPEC_RE.match(c_spec):
            raise ValueError(
                f"{src_path}:{lineno}: invalid file:line:col spec '@{loc_spec}'"
            )
        return (
            f_suf,
            parse_line_spec(l_spec, lineno),
            parse_col_spec(c_spec),
            c_spec,
            True,
        )

    raise ValueError(
        f"{src_path}:{lineno}: invalid expected-error location spec '@{loc_spec}'"
    )


def parse_annotations(src_path: Path) -> Tuple[str, List[Expectation], List[str]]:
    """Parse CATEGORY, FLAGS, and all expected-error annotations from a .c file."""
    text = src_path.read_text(encoding="utf-8", errors="replace")
    category = src_path.parent.name
    expectations: List[Expectation] = []
    extra_flags: List[str] = []

    for lineno, line in enumerate(text.splitlines(), start=1):
        cat_m = CATEGORY_RE.search(line)
        if cat_m:
            category = cat_m.group(1).strip()

        flags_m = FLAGS_RE.search(line)
        if flags_m:
            extra_flags.extend(shlex.split(flags_m.group(1).strip()))

        for m in ANNOTATION_RE.finditer(line):
            loc_spec = m.group(1)
            pattern = m.group(2)
            file_suffix, lines, col_ranges, col_raw, exact_line = parse_location_spec(
                loc_spec, lineno, src_path
            )
            expectations.append(
                Expectation(
                    file_suffix=file_suffix,
                    lines=lines,
                    col_ranges=col_ranges,
                    col_raw=col_raw,
                    pattern=pattern,
                    exact_line=exact_line,
                    source_line=lineno,
                )
            )

    return category, expectations, extra_flags


def parse_diagnostics(output: str) -> List[Diagnostic]:
    """Parse structured <file>:<line>[:<col>]: (fatal )?error: <message> lines."""
    clean = ANSI_RE.sub("", output)
    diagnostics: List[Diagnostic] = []
    for raw_line in clean.splitlines():
        m = DIAG_LINE_RE.match(raw_line)
        if not m:
            continue
        rep_file = m.group(1).strip()
        rep_line = int(m.group(2))
        rep_col = int(m.group(3)) if m.group(3) is not None else None
        rep_msg = m.group(4).strip()
        diagnostics.append(
            Diagnostic(file=rep_file, line=rep_line, col=rep_col, message=rep_msg)
        )
    return diagnostics


def file_matches(rep_file: str, src_path: Path, file_suffix: Optional[str]) -> bool:
    """Check if reported diagnostic filename matches expected source or suffix."""
    norm_rep = rep_file.replace("\\", "/")
    if file_suffix is None:
        target_name = src_path.name
        norm_src = str(src_path).replace("\\", "/")
        return (
            norm_rep == norm_src
            or Path(norm_rep).name == target_name
            or norm_rep.endswith("/" + target_name)
        )

    suf = file_suffix.replace("\\", "/").lstrip("./")
    if not suf:
        return False
    if norm_rep == suf or norm_rep.endswith("/" + suf):
        return True
    if "/" not in suf and Path(norm_rep).name == suf:
        return True
    return False


def line_matches(rep_line: int, exp_lines: List[int], exact: bool) -> bool:
    if exact:
        return rep_line in exp_lines
    return any(abs(rep_line - e) <= 1 for e in exp_lines)


def col_matches(
    rep_col: Optional[int],
    col_ranges: Optional[List[Tuple[int, int]]],
    require_col: bool,
) -> bool:
    if col_ranges is not None:
        if rep_col is None or rep_col < 1:
            return False
        return any(lo <= rep_col <= hi for lo, hi in col_ranges)
    if require_col:
        return rep_col is not None and rep_col >= 1
    return True


def verify_expectations(
    diagnostics: List[Diagnostic],
    expectations: List[Expectation],
    src_path: Path,
    require_col: bool = False,
) -> Tuple[bool, str]:
    """Verify every expectation matches a structured diagnostic at file:line[:col]."""
    if not diagnostics:
        return (
            False,
            "no structured '<file>:<line>[:<col>]: error:' diagnostic found in output",
        )

    for exp in expectations:
        exp_file_label = exp.file_suffix or src_path.name

        file_diags = [
            d for d in diagnostics if file_matches(d.file, src_path, exp.file_suffix)
        ]
        if not file_diags:
            got_files = sorted({d.file for d in diagnostics})
            return (
                False,
                f"expected diagnostic in file {exp_file_label!r}, got {got_files}",
            )

        line_diags = [
            d for d in file_diags if line_matches(d.line, exp.lines, exp.exact_line)
        ]
        if not line_diags:
            got_lines = sorted({d.line for d in file_diags})
            tol = "" if exp.exact_line else " (+/-1)"
            return (
                False,
                f"expected {exp_file_label}:{exp.lines}{tol}, got lines {got_lines}",
            )

        col_diags = [
            d
            for d in line_diags
            if col_matches(d.col, exp.col_ranges, require_col)
        ]
        if not col_diags:
            got_locs = [f"{d.line}:{d.col}" for d in line_diags]
            col_desc = exp.col_raw if exp.col_raw is not None else ">=1"
            return (
                False,
                f"expected {exp_file_label}:{exp.lines}:{col_desc}, got {got_locs}",
            )

        msg_matched = any(
            re.search(exp.pattern, d.message, re.IGNORECASE) for d in col_diags
        )
        if not msg_matched:
            got_msgs = [
                f"{Path(d.file).name}:{d.line}:{d.col}: {d.message}"
                for d in col_diags
            ]
            return (
                False,
                f"regex {exp.pattern!r} did not match diagnostic message(s): {got_msgs}",
            )

    return True, ""


def detect_crash(returncode: int, combined_output: str) -> Optional[str]:
    """Return a crash reason string if the compiler crashed, else None."""
    if returncode < 0:
        sig_num = -returncode
        try:
            sig_name = signal.Signals(sig_num).name
        except ValueError:
            sig_name = f"SIG{sig_num}"
        return f"killed by signal {sig_name} ({returncode})"
    if returncode in CRASH_EXIT_CODES:
        return f"crash exit code {returncode}"
    for marker in CRASH_MARKERS:
        if marker in combined_output:
            return f"crash marker detected: {marker}"
    return None


def run_with_timeout(
    cmd: List[str],
    timeout_sec: float,
    env: Optional[Dict[str, str]] = None,
) -> Tuple[int, str, str, bool, float]:
    """Execute cmd in its own process group with strict SIGKILL timeout."""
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
            out_b, err_b = proc.communicate(timeout=2.0)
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


def resolve_compiler_bin(compiler: str, override: Optional[str]) -> str:
    if override:
        return override
    if compiler == "gcc":
        return "gcc"
    if compiler == "clang":
        return "clang"
    if compiler == "gpucc":
        return str(REPO_ROOT / "build" / "gpucc")
    if compiler == "gpucc-client":
        return str(REPO_ROOT / "build" / "gpucc-client")
    raise ValueError(f"Unsupported compiler: {compiler}")


def build_command_and_env(
    compiler: str,
    compiler_bin: str,
    src_path: Path,
    tmp_dir: Path,
    test_idx: int,
    daemon_sock: Optional[str],
    use_verify: bool = True,
    timeout_sec: float = 10.0,
    pedantic_c99: bool = True,
    extra_flags: Optional[List[str]] = None,
) -> Tuple[List[str], Dict[str, str]]:
    env = os.environ.copy()
    # Force C locale for consistent GCC/Clang diagnostic messages
    env["LC_ALL"] = "C"

    flags: List[str] = []
    if pedantic_c99:
        flags.extend(["-std=c99", "-pedantic-errors"])
    if extra_flags:
        flags.extend(extra_flags)

    if compiler in ("gcc", "clang"):
        cmd = [compiler_bin] + flags + ["-fsyntax-only", str(src_path)]
    elif compiler in ("gpucc", "gpucc-client"):
        tmp_obj = tmp_dir / f"obj_{test_idx:04d}_{src_path.stem}.o"
        cmd = [compiler_bin] + flags + ["-c", "-o", str(tmp_obj)]
        if use_verify:
            cmd.append("--verify")
        if compiler == "gpucc":
            env.pop("GPUCC_DAEMON", None)
        else:
            cmd.extend(["--timeout-ms", str(max(1000, int(timeout_sec * 1000)))])
            if daemon_sock:
                cmd.extend(["--daemon-sock", daemon_sock])
                env["GPUCC_DAEMON_SOCK"] = daemon_sock
        cmd.append(str(src_path))
    else:
        raise ValueError(f"Unsupported compiler: {compiler}")

    return cmd, env


def build_batch_command_and_env(
    compiler: str,
    compiler_bin: str,
    src_paths: List[Path],
    batch_out_dir: Path,
    daemon_sock: Optional[str],
    use_verify: bool = True,
    timeout_sec: float = 10.0,
) -> Tuple[List[str], Dict[str, str]]:
    env = os.environ.copy()
    env["LC_ALL"] = "C"
    flags = ["-std=c99", "-pedantic-errors"]

    if compiler in ("gcc", "clang"):
        cmd = [compiler_bin] + flags + ["-fsyntax-only"] + [str(p) for p in src_paths]
    elif compiler in ("gpucc", "gpucc-client"):
        batch_out_dir.mkdir(parents=True, exist_ok=True)
        cmd = [compiler_bin] + flags + ["-c", "--outdir", str(batch_out_dir)]
        if use_verify:
            cmd.append("--verify")
        if compiler == "gpucc":
            env.pop("GPUCC_DAEMON", None)
        else:
            cmd.extend(["--timeout-ms", str(max(1000, int(timeout_sec * 1000)))])
            if daemon_sock:
                cmd.extend(["--daemon-sock", daemon_sock])
                env["GPUCC_DAEMON_SOCK"] = daemon_sock
        cmd.extend(str(p) for p in src_paths)
    else:
        raise ValueError(f"Unsupported compiler: {compiler}")

    return cmd, env


def load_xfail_manifest(path: Path) -> Set[str]:
    """Load xfail manifest (JSON list, JSON dict with 'xfails' key, or newline text)."""
    if not path.exists():
        raise FileNotFoundError(f"xfail manifest not found: {path}")
    raw = path.read_text(encoding="utf-8").strip()
    if not raw:
        return set()
    if raw.startswith("{") or raw.startswith("["):
        data = json.loads(raw)
        if isinstance(data, list):
            return {str(x).strip() for x in data if str(x).strip()}
        if isinstance(data, dict):
            if "xfails" in data and isinstance(data["xfails"], list):
                return {str(x).strip() for x in data["xfails"] if str(x).strip()}
            return {str(k).strip() for k in data.keys()}
    result: Set[str] = set()
    for line in raw.splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            result.add(line)
    return result


def write_xfail_manifest(path: Path, failed_tests: List[str], compiler: str, level: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.suffix == ".json":
        payload = {
            "compiler": compiler,
            "level": level,
            "count": len(failed_tests),
            "xfails": sorted(failed_tests),
        }
        path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    else:
        header = f"# Auto-generated xfail manifest for {compiler} (level={level})\n"
        body = "\n".join(sorted(failed_tests)) + ("\n" if failed_tests else "")
        path.write_text(header + body, encoding="utf-8")


def run_single_test(
    test_idx: int,
    src_path: Path,
    rel_path: str,
    compiler: str,
    compiler_bin: str,
    level: str,
    timeout_sec: float,
    tmp_dir: Path,
    daemon_sock: Optional[str],
    xfails: Set[str],
    use_verify: bool = True,
    require_col: bool = False,
) -> Dict[str, object]:
    category, expectations, extra_flags = parse_annotations(src_path)
    cmd, env = build_command_and_env(
        compiler,
        compiler_bin,
        src_path,
        tmp_dir,
        test_idx,
        daemon_sock,
        use_verify=use_verify,
        timeout_sec=timeout_sec,
        pedantic_c99=True,
        extra_flags=extra_flags,
    )

    hard_timeout = timeout_sec + 3.0 if compiler == "gpucc-client" else timeout_sec
    rc, stdout, stderr, timed_out, elapsed = run_with_timeout(cmd, hard_timeout, env=env)
    combined = (stderr + "\n" + stdout).strip()
    is_xfail = rel_path in xfails

    if timed_out or rc == 124:
        return {
            "test": rel_path,
            "category": category,
            "status": "TIMEOUT",
            "returncode": rc,
            "duration_sec": round(elapsed, 4),
            "reason": f"timed out after {timeout_sec}s (rc={rc})",
            "stderr": stderr[:1000],
        }

    crash_reason = detect_crash(rc, combined)
    if crash_reason is not None:
        return {
            "test": rel_path,
            "category": category,
            "status": "CRASH",
            "returncode": rc,
            "duration_sec": round(elapsed, 4),
            "reason": crash_reason,
            "stderr": stderr[:1000],
        }

    passed = True
    reason = ""
    if rc == 0:
        passed = False
        reason = "compiler exited 0 (silently accepted invalid C)"
    elif level == "diagnostic":
        if not expectations:
            passed = False
            reason = "no expected-error annotation found in test file"
        else:
            diagnostics = parse_diagnostics(stderr or combined)
            passed, reason = verify_expectations(
                diagnostics, expectations, src_path, require_col=require_col
            )

    if passed:
        status = "XPASS" if is_xfail else "PASS"
    else:
        status = "XFAIL" if is_xfail else "FAIL"

    return {
        "test": rel_path,
        "category": category,
        "status": status,
        "returncode": rc,
        "duration_sec": round(elapsed, 4),
        "reason": reason,
        "stderr": stderr[:1000] if status in ("FAIL", "CRASH", "TIMEOUT") else "",
    }


def run_valid_guard_test(
    test_idx: int,
    src_path: Path,
    rel_path: str,
    compiler: str,
    compiler_bin: str,
    timeout_sec: float,
    tmp_dir: Path,
    daemon_sock: Optional[str],
    use_verify: bool = True,
) -> Dict[str, object]:
    _, _, extra_flags = parse_annotations(src_path)
    cmd, env = build_command_and_env(
        compiler,
        compiler_bin,
        src_path,
        tmp_dir,
        test_idx,
        daemon_sock,
        use_verify=use_verify,
        timeout_sec=timeout_sec,
        pedantic_c99=False,
        extra_flags=extra_flags,
    )

    hard_timeout = timeout_sec + 3.0 if compiler == "gpucc-client" else timeout_sec
    rc, stdout, stderr, timed_out, elapsed = run_with_timeout(cmd, hard_timeout, env=env)
    combined = (stderr + "\n" + stdout).strip()

    if timed_out or rc == 124:
        return {
            "test": rel_path,
            "status": "TIMEOUT",
            "returncode": rc,
            "duration_sec": round(elapsed, 4),
            "reason": f"timed out after {timeout_sec}s (rc={rc})",
            "stderr": stderr[:1000],
        }

    crash_reason = detect_crash(rc, combined)
    if crash_reason is not None:
        return {
            "test": rel_path,
            "status": "CRASH",
            "returncode": rc,
            "duration_sec": round(elapsed, 4),
            "reason": crash_reason,
            "stderr": stderr[:1000],
        }

    if rc != 0:
        return {
            "test": rel_path,
            "status": "FAIL",
            "returncode": rc,
            "duration_sec": round(elapsed, 4),
            "reason": f"false positive rejection (exited {rc})",
            "stderr": stderr[:1000],
        }

    return {
        "test": rel_path,
        "status": "PASS",
        "returncode": rc,
        "duration_sec": round(elapsed, 4),
        "reason": "",
        "stderr": "",
    }


def run_batch_check_item(
    batch_idx: int,
    valid_path: Path,
    neg_path: Path,
    neg_rel: str,
    compiler: str,
    compiler_bin: str,
    level: str,
    timeout_sec: float,
    tmp_dir: Path,
    daemon_sock: Optional[str],
    use_verify: bool = True,
) -> Dict[str, object]:
    _, expectations, _ = parse_annotations(neg_path)
    batch_out = tmp_dir / f"batch_{batch_idx:04d}"
    cmd, env = build_batch_command_and_env(
        compiler,
        compiler_bin,
        [valid_path, neg_path],
        batch_out,
        daemon_sock,
        use_verify=use_verify,
        timeout_sec=timeout_sec,
    )

    hard_timeout = timeout_sec + 3.0 if compiler == "gpucc-client" else timeout_sec
    rc, stdout, stderr, timed_out, elapsed = run_with_timeout(cmd, hard_timeout, env=env)
    combined = (stderr + "\n" + stdout).strip()
    label = f"[{valid_path.name}, {neg_rel}]"

    if timed_out or rc == 124:
        return {
            "test": label,
            "status": "TIMEOUT",
            "returncode": rc,
            "duration_sec": round(elapsed, 4),
            "reason": f"timed out after {timeout_sec}s (rc={rc})",
            "stderr": stderr[:1000],
        }

    crash_reason = detect_crash(rc, combined)
    if crash_reason is not None:
        return {
            "test": label,
            "status": "CRASH",
            "returncode": rc,
            "duration_sec": round(elapsed, 4),
            "reason": crash_reason,
            "stderr": stderr[:1000],
        }

    if rc == 0:
        return {
            "test": label,
            "status": "FAIL",
            "returncode": rc,
            "duration_sec": round(elapsed, 4),
            "reason": "batch exited 0 despite invalid TU",
            "stderr": stderr[:1000],
        }

    # Verify stderr identifies negative_test.c (or its expected header/virtual file)
    expected_suffixes: List[Optional[str]] = []
    for exp in expectations:
        if exp.file_suffix not in expected_suffixes:
            expected_suffixes.append(exp.file_suffix)
    if not expected_suffixes:
        expected_suffixes = [None]

    clean_out = ANSI_RE.sub("", stderr or combined)
    diagnostics = parse_diagnostics(clean_out)

    if level == "diagnostic" or compiler in ("gcc", "clang"):
        valid_errs = [
            d for d in diagnostics if file_matches(d.file, valid_path, None)
        ]
        if valid_errs:
            return {
                "test": label,
                "status": "FAIL",
                "returncode": rc,
                "duration_sec": round(elapsed, 4),
                "reason": f"unexpected error in valid guard {valid_path.name}: {valid_errs[0].message}",
                "stderr": stderr[:1000],
            }
        neg_identified = any(
            file_matches(d.file, neg_path, suf)
            for d in diagnostics
            for suf in expected_suffixes
        )
    else:
        expected_names = {
            (Path(suf).name if suf else neg_path.name) for suf in expected_suffixes
        }
        expected_names.add(neg_path.name)
        neg_identified = any(name in clean_out for name in expected_names)

    if not neg_identified:
        return {
            "test": label,
            "status": "FAIL",
            "returncode": rc,
            "duration_sec": round(elapsed, 4),
            "reason": f"stderr did not identify {neg_path.name} (or expected header/virtual file)",
            "stderr": stderr[:1000],
        }

    return {
        "test": label,
        "status": "PASS",
        "returncode": rc,
        "duration_sec": round(elapsed, 4),
        "reason": "",
        "stderr": "",
    }


def discover_tests(
    test_dir: Path,
    categories: Optional[List[str]],
    substr_filter: Optional[str],
) -> List[Tuple[Path, str]]:
    cat_set = None
    if categories:
        cat_set = set()
        for item in categories:
            for part in item.split(","):
                if part.strip():
                    cat_set.add(part.strip())

    tests: List[Tuple[Path, str]] = []
    for p in sorted(test_dir.rglob("*.c")):
        rel_parts = p.relative_to(test_dir).parts
        if any(part in EXCLUDED_DIRS for part in rel_parts):
            continue
        rel = p.relative_to(test_dir).as_posix()
        cat = p.parent.name
        if cat_set is not None and cat not in cat_set:
            continue
        if substr_filter and substr_filter not in rel:
            continue
        tests.append((p, rel))
    return tests


def discover_valid_guards(
    test_dir: Path,
    substr_filter: Optional[str],
) -> List[Tuple[Path, str]]:
    guard_dir = test_dir / "valid_guards"
    if not guard_dir.is_dir():
        return []
    tests: List[Tuple[Path, str]] = []
    for p in sorted(guard_dir.rglob("*.c")):
        rel = p.relative_to(test_dir).as_posix()
        if substr_filter and substr_filter not in rel:
            continue
        tests.append((p, rel))
    return tests


def pick_c99_valid_guard(test_dir: Path, tmp_dir: Path) -> Path:
    """Pick a strict-C99 valid guard for multi-TU batch checking."""
    guard_dir = test_dir / "valid_guards"
    if guard_dir.is_dir():
        for p in sorted(guard_dir.glob("*.c")):
            _, _, flags = parse_annotations(p)
            if "-std=c99" in flags and "-pedantic-errors" in flags:
                return p
    fallback = tmp_dir / "_batch_valid_c99_guard.c"
    fallback.write_text("int _gpucc_batch_valid_guard(int x) { return x + 1; }\n", encoding="utf-8")
    return fallback


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Run Stage 3 Negative C99 Diagnostic Test Suite."
    )
    parser.add_argument(
        "--compiler",
        choices=["gcc", "clang", "gpucc", "gpucc-client"],
        default="gcc",
        help="Compiler frontend to test (default: gcc)",
    )
    parser.add_argument(
        "--compiler-bin",
        default=None,
        help="Explicit path to compiler binary (overrides default for --compiler)",
    )
    parser.add_argument(
        "--test-dir",
        type=Path,
        default=DEFAULT_TEST_DIR,
        help=f"Root directory of negative tests (default: {DEFAULT_TEST_DIR})",
    )
    parser.add_argument(
        "--category",
        action="append",
        default=None,
        help="Filter by category (repeatable or comma-separated)",
    )
    parser.add_argument(
        "--filter",
        default=None,
        help="Substring filter on relative test path",
    )
    parser.add_argument(
        "--level",
        choices=["reject", "diagnostic"],
        default=None,
        help="Verification level (default: diagnostic for gcc/clang, reject for gpucc/gpucc-client)",
    )
    parser.add_argument(
        "--require-col",
        action="store_true",
        help="Require column number >= 1 on every matched diagnostic in --level diagnostic",
    )
    parser.add_argument(
        "--check-valid-guards",
        action="store_true",
        help="Compile positive zero-false-positive guard tests in valid_guards/ and assert rc == 0",
    )
    parser.add_argument(
        "--batch-check",
        action="store_true",
        help="Run multi-TU [valid_guard.c, negative_test.c] batch checks",
    )
    parser.add_argument(
        "--batch-sample",
        type=int,
        default=0,
        help="Max negative tests to run in --batch-check (0 = all non-xfail tests)",
    )
    parser.add_argument(
        "--jobs",
        "-j",
        type=int,
        default=None,
        help="Parallel worker count (default: min(32, cpu_count) for gcc/clang, 1 for gpucc)",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=10.0,
        help="Per-test timeout in seconds (default: 10.0)",
    )
    parser.add_argument(
        "--daemon-sock",
        default=None,
        help="Unix socket path for gpucc-client",
    )
    parser.add_argument(
        "--no-verify",
        action="store_true",
        help="Do not pass --verify to gpucc/gpucc-client (test raw gpucc behavior)",
    )
    parser.add_argument(
        "--xfail",
        type=Path,
        default=None,
        help="Path to xfail manifest (JSON or newline-delimited list)",
    )
    parser.add_argument(
        "--write-xfail",
        type=Path,
        default=None,
        help="Write non-passing tests (FAIL/XFAIL) to an xfail manifest file",
    )
    parser.add_argument(
        "--json-out",
        type=Path,
        default=None,
        help="Write detailed JSON results to this file",
    )
    parser.add_argument(
        "--verbose",
        "-v",
        action="store_true",
        help="Print per-test output",
    )
    args = parser.parse_args()

    level = args.level
    if level is None:
        level = "diagnostic" if args.compiler in ("gcc", "clang") else "reject"

    jobs = args.jobs
    if jobs is None:
        jobs = min(32, os.cpu_count() or 4) if args.compiler in ("gcc", "clang") else 1
    jobs = max(1, jobs)

    compiler_bin = resolve_compiler_bin(args.compiler, args.compiler_bin)
    if args.compiler in ("gcc", "clang"):
        if shutil.which(compiler_bin) is None and not Path(compiler_bin).exists():
            print(f"ERROR: compiler binary not found: {compiler_bin}", file=sys.stderr)
            return 2
    else:
        if not Path(compiler_bin).exists():
            print(f"ERROR: compiler binary not found: {compiler_bin}", file=sys.stderr)
            return 2

    if not args.test_dir.is_dir():
        print(f"ERROR: test directory not found: {args.test_dir}", file=sys.stderr)
        return 2

    xfails: Set[str] = set()
    if args.xfail:
        xfails = load_xfail_manifest(args.xfail)

    overall_ok = True
    json_payload: Dict[str, object] = {
        "compiler": args.compiler,
        "compiler_bin": compiler_bin,
        "level": level,
    }

    tmp_dir = Path(tempfile.mkdtemp(prefix="gpucc_stage3_diag_"))
    try:
        # Mode 1: --check-valid-guards
        if args.check_valid_guards:
            guards = discover_valid_guards(args.test_dir, args.filter)
            if not guards:
                print(
                    f"ERROR: no valid guard .c tests found under {args.test_dir / 'valid_guards'}",
                    file=sys.stderr,
                )
                return 2
            t_start = time.monotonic()
            guard_results: List[Dict[str, object]] = []
            if jobs == 1:
                for idx, (src_path, rel) in enumerate(guards):
                    guard_results.append(
                        run_valid_guard_test(
                            idx,
                            src_path,
                            rel,
                            args.compiler,
                            compiler_bin,
                            args.timeout,
                            tmp_dir,
                            args.daemon_sock,
                            use_verify=not args.no_verify,
                        )
                    )
            else:
                with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
                    futs = [
                        pool.submit(
                            run_valid_guard_test,
                            idx,
                            src_path,
                            rel,
                            args.compiler,
                            compiler_bin,
                            args.timeout,
                            tmp_dir,
                            args.daemon_sock,
                            not args.no_verify,
                        )
                        for idx, (src_path, rel) in enumerate(guards)
                    ]
                    for fut in futs:
                        guard_results.append(fut.result())

            guard_time = time.monotonic() - t_start
            guard_results.sort(key=lambda r: str(r["test"]))
            gcounts = defaultdict(int)
            for r in guard_results:
                st = str(r["status"])
                gcounts[st] += 1
                if args.verbose or st != "PASS":
                    line = f"[{st:7s}] {r['test']}"
                    if r["reason"]:
                        line += f" — {r['reason']}"
                    print(line)
                    if st != "PASS" and r["stderr"]:
                        for err_line in str(r["stderr"]).splitlines()[:6]:
                            print(f"          {err_line}")

            print("\n=== Valid Guards Summary ===")
            print(
                f"Compiler: {args.compiler} ({compiler_bin}) | "
                f"Guards: {len(guard_results)} | Time: {guard_time:.2f}s"
            )
            print(
                f"PASS: {gcounts['PASS']}  FAIL: {gcounts['FAIL']}  "
                f"CRASH: {gcounts['CRASH']}  TIMEOUT: {gcounts['TIMEOUT']}"
            )
            json_payload["valid_guards"] = {
                "total": len(guard_results),
                "duration_sec": round(guard_time, 4),
                "counts": {k: gcounts[k] for k in ("PASS", "FAIL", "CRASH", "TIMEOUT")},
                "results": guard_results,
            }
            if gcounts["FAIL"] or gcounts["CRASH"] or gcounts["TIMEOUT"]:
                overall_ok = False

        # Mode 2: --batch-check
        if args.batch_check:
            tests = discover_tests(args.test_dir, args.category, args.filter)
            neg_tests = [(p, rel) for p, rel in tests if rel not in xfails]
            if args.batch_sample > 0:
                neg_tests = neg_tests[: args.batch_sample]
            if not neg_tests:
                print("ERROR: no non-xfail negative tests found for --batch-check", file=sys.stderr)
                return 2
            valid_guard_path = pick_c99_valid_guard(args.test_dir, tmp_dir)
            t_start = time.monotonic()
            batch_results: List[Dict[str, object]] = []
            if jobs == 1:
                for idx, (neg_path, neg_rel) in enumerate(neg_tests):
                    batch_results.append(
                        run_batch_check_item(
                            idx,
                            valid_guard_path,
                            neg_path,
                            neg_rel,
                            args.compiler,
                            compiler_bin,
                            level,
                            args.timeout,
                            tmp_dir,
                            args.daemon_sock,
                            use_verify=not args.no_verify,
                        )
                    )
            else:
                with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
                    futs = [
                        pool.submit(
                            run_batch_check_item,
                            idx,
                            valid_guard_path,
                            neg_path,
                            neg_rel,
                            args.compiler,
                            compiler_bin,
                            level,
                            args.timeout,
                            tmp_dir,
                            args.daemon_sock,
                            not args.no_verify,
                        )
                        for idx, (neg_path, neg_rel) in enumerate(neg_tests)
                    ]
                    for fut in futs:
                        batch_results.append(fut.result())

            batch_time = time.monotonic() - t_start
            batch_results.sort(key=lambda r: str(r["test"]))
            bcounts = defaultdict(int)
            for r in batch_results:
                st = str(r["status"])
                bcounts[st] += 1
                if args.verbose or st != "PASS":
                    line = f"[{st:7s}] {r['test']}"
                    if r["reason"]:
                        line += f" — {r['reason']}"
                    print(line)
                    if st != "PASS" and r["stderr"]:
                        for err_line in str(r["stderr"]).splitlines()[:6]:
                            print(f"          {err_line}")

            print("\n=== Multi-TU Batch Check Summary ===")
            print(
                f"Compiler: {args.compiler} ({compiler_bin}) | Level: {level} | "
                f"Valid Guard: {valid_guard_path.name} | Batches: {len(batch_results)} | "
                f"Time: {batch_time:.2f}s"
            )
            print(
                f"PASS: {bcounts['PASS']}  FAIL: {bcounts['FAIL']}  "
                f"CRASH: {bcounts['CRASH']}  TIMEOUT: {bcounts['TIMEOUT']}"
            )
            json_payload["batch_check"] = {
                "valid_guard": valid_guard_path.name,
                "total": len(batch_results),
                "duration_sec": round(batch_time, 4),
                "counts": {k: bcounts[k] for k in ("PASS", "FAIL", "CRASH", "TIMEOUT")},
                "results": batch_results,
            }
            if bcounts["FAIL"] or bcounts["CRASH"] or bcounts["TIMEOUT"]:
                overall_ok = False

        # Mode 3 (Default): Negative Diagnostic Suite
        if not args.check_valid_guards and not args.batch_check:
            tests = discover_tests(args.test_dir, args.category, args.filter)
            if not tests:
                print(f"ERROR: no .c tests found under {args.test_dir}", file=sys.stderr)
                return 2

            t_start = time.monotonic()
            results: List[Dict[str, object]] = []
            if jobs == 1:
                for idx, (src_path, rel) in enumerate(tests):
                    res = run_single_test(
                        idx,
                        src_path,
                        rel,
                        args.compiler,
                        compiler_bin,
                        level,
                        args.timeout,
                        tmp_dir,
                        args.daemon_sock,
                        xfails,
                        use_verify=not args.no_verify,
                        require_col=args.require_col,
                    )
                    results.append(res)
            else:
                with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
                    futures = [
                        pool.submit(
                            run_single_test,
                            idx,
                            src_path,
                            rel,
                            args.compiler,
                            compiler_bin,
                            level,
                            args.timeout,
                            tmp_dir,
                            args.daemon_sock,
                            xfails,
                            not args.no_verify,
                            args.require_col,
                        )
                        for idx, (src_path, rel) in enumerate(tests)
                    ]
                    for fut in futures:
                        results.append(fut.result())

            total_time = time.monotonic() - t_start
            results.sort(key=lambda r: str(r["test"]))

            counts = defaultdict(int)
            by_category: Dict[str, Dict[str, int]] = defaultdict(lambda: defaultdict(int))
            for r in results:
                st = str(r["status"])
                cat = str(r["category"])
                counts[st] += 1
                by_category[cat][st] += 1
                if args.verbose or st in ("FAIL", "CRASH", "TIMEOUT", "XPASS"):
                    line = f"[{st:7s}] {r['test']}"
                    if r["reason"]:
                        line += f" — {r['reason']}"
                    print(line)
                    if st in ("FAIL", "CRASH", "TIMEOUT") and r["stderr"]:
                        for err_line in str(r["stderr"]).splitlines()[:6]:
                            print(f"          {err_line}")

            print("\n=== Diagnostic Suite Summary ===")
            print(
                f"Compiler: {args.compiler} ({compiler_bin}) | Level: {level} | "
                f"Tests: {len(results)} | Time: {total_time:.2f}s"
            )
            print(
                f"PASS: {counts['PASS']}  XFAIL: {counts['XFAIL']}  FAIL: {counts['FAIL']}  "
                f"XPASS: {counts['XPASS']}  CRASH: {counts['CRASH']}  TIMEOUT: {counts['TIMEOUT']}"
            )
            print("\nPer-Category Breakdown:")
            for cat in sorted(by_category.keys()):
                c = by_category[cat]
                total_cat = sum(c.values())
                print(
                    f"  {cat:16s} ({total_cat:2d}): "
                    f"PASS={c['PASS']} XFAIL={c['XFAIL']} FAIL={c['FAIL']} "
                    f"XPASS={c['XPASS']} CRASH={c['CRASH']} TIMEOUT={c['TIMEOUT']}"
                )

            if args.write_xfail:
                to_xfail = [
                    str(r["test"])
                    for r in results
                    if r["status"] in ("FAIL", "XFAIL")
                ]
                write_xfail_manifest(args.write_xfail, to_xfail, args.compiler, level)
                print(f"\nWrote {len(to_xfail)} xfail entries to {args.write_xfail}")

            json_payload.update(
                {
                    "total": len(results),
                    "duration_sec": round(total_time, 4),
                    "counts": {
                        k: counts[k]
                        for k in ("PASS", "XFAIL", "FAIL", "XPASS", "CRASH", "TIMEOUT")
                    },
                    "by_category": {
                        cat: {
                            k: by_category[cat][k]
                            for k in ("PASS", "XFAIL", "FAIL", "XPASS", "CRASH", "TIMEOUT")
                        }
                        for cat in sorted(by_category.keys())
                    },
                    "results": results,
                }
            )
            if counts["FAIL"] or counts["CRASH"] or counts["TIMEOUT"]:
                overall_ok = False
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)

    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(json_payload, indent=2) + "\n", encoding="utf-8")
        print(f"Wrote JSON report to {args.json_out}")

    return 0 if overall_ok else 1


if __name__ == "__main__":
    sys.exit(main())
