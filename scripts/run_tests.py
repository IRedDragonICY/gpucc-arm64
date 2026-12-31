#!/usr/bin/env python3
"""
High-Throughput Parallel Conformance, Preprocessor, Snapshot & Mode-Equivalence
Test Runner for gpucc (also validated against gcc and clang golden references).

Pure Python 3.12 stdlib, zero third-party dependencies.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import glob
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
from typing import Dict, List, Optional, Sequence, Tuple, Union

REPO_ROOT = Path(__file__).resolve().parent.parent
TESTS_DIR = REPO_ROOT / "tests"
CONF_DIR = TESTS_DIR / "conformance"
C11_C23_DIR = TESTS_DIR / "c11_c23"
PP_DIR = TESTS_DIR / "preprocessor"
SNAP_DIR = TESTS_DIR / "snapshots"

FLAGS_RE = re.compile(r"^\s*//\s*FLAGS:\s*(.+?)\s*$")
EXTRA_SOURCES_RE = re.compile(r"^\s*//\s*EXTRA_SOURCES:\s*(.+?)\s*$")

def _default_gpucc_bin(name: str) -> str:
    local = REPO_ROOT / "build" / name
    if local.exists():
        return str(local)
    fallback = Path("/root/gpucc/build") / name
    if fallback.exists():
        return str(fallback)
    return str(local)


DEFAULT_BINS = {
    "gcc": "gcc",
    "clang": "clang",
    "gpucc": _default_gpucc_bin("gpucc"),
    "gpucc-client": _default_gpucc_bin("gpucc-client"),
}


# ---------------------------------------------------------------------------
# Subprocess execution with anti-deadlock process-group kill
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


def first_err_line(raw: bytes, limit: int = 160) -> str:
    txt = raw.decode("utf-8", "replace").strip()
    if not txt:
        return ""
    for line in txt.splitlines():
        s = line.strip()
        if s:
            return s.replace("\t", " ")[:limit]
    return ""


def classify_compile_failure(returncode: int, stdout: bytes, stderr: bytes, verify: bool) -> Tuple[str, str]:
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
        for line in combined.splitlines():
            if any(k in line.lower() for k in ("verify", "unmatched", "invariant")):
                err_line = line.strip().replace("\t", " ")[:160]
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
        for kw in ("undefined reference", "multiple definition", "relocation", "collect2", "ld:"):
            found_l = False
            for line in combined.splitlines():
                if kw in line.lower():
                    err_line = line.strip().replace("\t", " ")[:160]
                    found_l = True
                    break
            if found_l:
                break
        return "LINK_FAIL", f"link exit {returncode}: {err_line}"
    if returncode < 0:
        sig = -returncode
        try:
            sname = signal.Signals(sig).name
        except ValueError:
            sname = f"SIG{sig}"
        return "COMPILER_CRASH", f"compiler killed by {sname}: {err_line}"
    return "COMPILE_FAIL", f"compile exit {returncode}: {err_line}"


def format_signal_name(returncode: int) -> str:
    sig = -returncode
    try:
        return signal.Signals(sig).name
    except ValueError:
        return f"SIG{sig}"


# ---------------------------------------------------------------------------
# C99 Token-Normalized Preprocessor Output Comparator
# ---------------------------------------------------------------------------

_C_TOKEN_RE = re.compile(
    r"""
    \s+                                         # whitespace (skipped)
    | //[^\n]*                                  # line comment (skipped)
    | /\*.*?\*/                                 # block comment (skipped)
    | (?:u8|[uUL])?"(?:\\.|[^"\\])*"            # string literal (including C11/C23 u8/u/U/L)
    | (?:\.[0-9]|[0-9])(?:[0-9A-Za-z_.]|'[0-9A-Za-z_]|[eEpP][+-])*  # pp-number (with C23 digit separators)
    | (?:u8|[uUL])?'(?:\\.|[^'\\])*'            # char literal (including C11/C23 u8/u/U/L)
    | [A-Za-z_][A-Za-z0-9_]*                    # identifier / keyword
    | <<=|>>=|\.\.\.|->|\+\+|--|<<|>>|<=|>=|==|!=|&&|\|\||\+=|-=|\*=|/=|%=|&=|\^=|\|=|\#\#
    | [^\s]                                     # single-char punctuator
    """,
    re.VERBOSE | re.DOTALL,
)


def strip_pp_linemarkers(text: str) -> str:
    """Remove preprocessor # line markers and #pragma lines while preserving C tokens."""
    out_lines: List[str] = []
    for line in text.splitlines():
        s = line.lstrip()
        if s.startswith("#"):
            # Standard GCC/Clang linemarker: `# 123 "file.c"` or `#line ...` or `#pragma ...`
            if (
                len(s) == 1
                or re.match(r"^#\s*\d+\b", s)
                or re.match(r"^#\s*(line|pragma|ident)\b", s)
            ):
                continue
        out_lines.append(line)
    return "\n".join(out_lines)


def tokenize_c_pp(text: str) -> List[str]:
    cleaned = strip_pp_linemarkers(text)
    tokens: List[str] = []
    for m in _C_TOKEN_RE.finditer(cleaned):
        tok = m.group(0)
        if not tok or tok[0].isspace() or tok.startswith("//") or tok.startswith("/*"):
            continue
        tokens.append(tok)
    return tokens


def diff_pp_tokens(dut_text: str, ref_text: str) -> Optional[str]:
    dut_toks = tokenize_c_pp(dut_text)
    ref_toks = tokenize_c_pp(ref_text)
    if dut_toks == ref_toks:
        return None
    n = min(len(dut_toks), len(ref_toks))
    for i in range(n):
        if dut_toks[i] != ref_toks[i]:
            ctx_dut = " ".join(dut_toks[max(0, i - 3) : i + 5])
            ctx_ref = " ".join(ref_toks[max(0, i - 3) : i + 5])
            return f"token #{i} mismatch: got '{dut_toks[i]}' vs ref '{ref_toks[i]}' (got: [{ctx_dut}] | ref: [{ctx_ref}])"
    return f"token count mismatch: got {len(dut_toks)} vs ref {len(ref_toks)}"


# ---------------------------------------------------------------------------
# Built-in FileCheck-lite Matcher for Stage-Isolated Snapshots
# ---------------------------------------------------------------------------

_FC_DIR_RE = re.compile(r"^\s*//\s*(MODE|CHECK-LABEL|CHECK-NEXT|CHECK-NOT|CHECK-DAG|CHECK)\s*:\s*(.*?)\s*$")
_FC_REGEX_SPLIT = re.compile(r"(\{\{.*?\}\})")


@dataclass
class SnapshotSpec:
    mode: str
    directives: List[Tuple[str, str, int]]  # (kind, pattern, src_line_no)


def parse_snapshot_spec(src_path: Path) -> SnapshotSpec:
    mode = ""
    directives: List[Tuple[str, str, int]] = []
    with open(src_path, "r", encoding="utf-8", errors="replace") as f:
        for lineno, line in enumerate(f, 1):
            m = _FC_DIR_RE.match(line)
            if not m:
                continue
            kind, pat = m.group(1), m.group(2)
            if kind == "MODE":
                mode = pat.strip().lower()
            else:
                directives.append((kind, pat, lineno))
    if not mode:
        raise ValueError(f"{src_path}: missing '// MODE: <pp|tokens|ir|objdump>' directive")
    return SnapshotSpec(mode=mode, directives=directives)


def compile_fc_pattern(pattern: str) -> re.Pattern:
    """Compile a FileCheck pattern supporting literal text and {{regex}} blocks."""
    parts = _FC_REGEX_SPLIT.split(pattern)
    regex_parts: List[str] = []
    for part in parts:
        if not part:
            continue
        if part.startswith("{{") and part.endswith("}}") and len(part) >= 4:
            regex_parts.append(part[2:-2])
        else:
            # Canonicalize runs of horizontal whitespace in literal text like LLVM FileCheck
            ws_chunks = re.split(r"[ \t]+", part)
            escaped = [re.escape(c) for c in ws_chunks]
            regex_parts.append(r"[ \t]+".join(escaped))
    return re.compile("".join(regex_parts))


def run_filecheck(spec: SnapshotSpec, output_text: str) -> Optional[str]:
    lines = output_text.splitlines()
    # Partition directives into regions delimited by CHECK-LABEL
    # Each block: (label_directive_or_None, body_directives)
    blocks: List[Tuple[Optional[Tuple[str, str, int]], List[Tuple[str, str, int]]]] = []
    cur_label: Optional[Tuple[str, str, int]] = None
    cur_body: List[Tuple[str, str, int]] = []
    for d in spec.directives:
        if d[0] == "CHECK-LABEL":
            if cur_label is not None or cur_body:
                blocks.append((cur_label, cur_body))
            cur_label = d
            cur_body = []
        else:
            cur_body.append(d)
    if cur_label is not None or cur_body:
        blocks.append((cur_label, cur_body))

    # First locate all CHECK-LABEL anchors in strictly increasing line order
    label_positions: List[Optional[int]] = []
    search_from = 0
    for lbl, _ in blocks:
        if lbl is None:
            label_positions.append(0)
            continue
        _, pat, srcline = lbl
        cre = compile_fc_pattern(pat)
        found = None
        for idx in range(search_from, len(lines)):
            if cre.search(lines[idx]):
                found = idx
                break
        if found is None:
            return f"line {srcline}: CHECK-LABEL not found: {pat}"
        label_positions.append(found)
        search_from = found + 1

    # Now validate each block within [start_line, end_line)
    for bi, (lbl, body) in enumerate(blocks):
        start_line = label_positions[bi]
        assert start_line is not None
        if lbl is not None:
            # Start searching body after the label line (or on the label line? LLVM FileCheck starts after label match)
            cur = start_line + 1
        else:
            cur = start_line

        if bi + 1 < len(blocks) and blocks[bi + 1][0] is not None:
            end_line = label_positions[bi + 1]
            assert end_line is not None
        else:
            end_line = len(lines)

        pending_nots: List[Tuple[str, re.Pattern, int]] = []
        has_prev_match = lbl is not None
        last_match_line = start_line if lbl is not None else -1

        def check_nots(lo: int, hi: int) -> Optional[str]:
            for npat, nre, nline in pending_nots:
                for idx in range(lo, hi):
                    if nre.search(lines[idx]):
                        return f"line {nline}: CHECK-NOT matched forbidden pattern '{npat}' at output line {idx + 1}: {lines[idx].strip()[:120]}"
            return None

        idx_d = 0
        while idx_d < len(body):
            kind, pat, srcline = body[idx_d]
            if kind == "CHECK-NOT":
                pending_nots.append((pat, compile_fc_pattern(pat), srcline))
                idx_d += 1
            elif kind == "CHECK-DAG":
                # Collect consecutive CHECK-DAG directives; match in any order within [cur, end_line)
                dag_group: List[Tuple[str, re.Pattern, int]] = []
                while idx_d < len(body) and body[idx_d][0] == "CHECK-DAG":
                    _, dpat, dline = body[idx_d]
                    dag_group.append((dpat, compile_fc_pattern(dpat), dline))
                    idx_d += 1
                matched_lines: List[int] = []
                for dpat, dre, dline in dag_group:
                    found = None
                    for lidx in range(cur, end_line):
                        if dre.search(lines[lidx]):
                            found = lidx
                            break
                    if found is None:
                        return f"line {dline}: CHECK-DAG not found: {dpat}"
                    matched_lines.append(found)
                min_m = min(matched_lines)
                max_m = max(matched_lines)
                err = check_nots(cur, min_m)
                if err:
                    return err
                pending_nots.clear()
                last_match_line = max_m
                cur = max_m + 1
                has_prev_match = True
            elif kind == "CHECK":
                cre = compile_fc_pattern(pat)
                found = None
                for lidx in range(cur, end_line):
                    if cre.search(lines[lidx]):
                        found = lidx
                        break
                if found is None:
                    return f"line {srcline}: CHECK not found: {pat}"
                err = check_nots(cur, found)
                if err:
                    return err
                pending_nots.clear()
                last_match_line = found
                cur = found + 1
                has_prev_match = True
                idx_d += 1
            elif kind == "CHECK-NEXT":
                cre = compile_fc_pattern(pat)
                if not has_prev_match:
                    return f"line {srcline}: CHECK-NEXT without preceding CHECK/CHECK-LABEL"
                next_idx = last_match_line + 1
                if next_idx >= end_line:
                    return f"line {srcline}: CHECK-NEXT reached end of region looking for: {pat}"
                if not cre.search(lines[next_idx]):
                    return (
                        f"line {srcline}: CHECK-NEXT mismatch at output line {next_idx + 1}: "
                        f"expected '{pat}', got '{lines[next_idx].strip()[:120]}'"
                    )
                pending_nots.clear()
                last_match_line = next_idx
                cur = next_idx + 1
                idx_d += 1

        # Trailing CHECK-NOTs cover [cur, end_line)
        err = check_nots(cur, end_line)
        if err:
            return err

    return None


# ---------------------------------------------------------------------------
# Test Case Discovery & Manifests
# ---------------------------------------------------------------------------

@dataclass
class TestCase:
    suite: str
    rel_path: str
    src_path: Path
    kind: str  # "exec", "preprocessor", "snapshot"
    include_dirs: List[Path] = field(default_factory=list)
    expected_stdout_path: Optional[Path] = None
    extra_flags_gcc: List[str] = field(default_factory=list)
    extra_flags_gpucc: List[str] = field(default_factory=list)
    extra_sources: List[Path] = field(default_factory=list)
    per_file_flags: List[str] = field(default_factory=list)
    has_explicit_std: bool = False

    @property
    def test_id(self) -> str:
        return f"{self.suite}/{self.rel_path}"


def parse_test_directives(
    src_path: Path, default_std: Optional[str] = None
) -> Tuple[List[str], List[Path], bool]:
    """Parse optional top-of-file // FLAGS: and // EXTRA_SOURCES: directives."""
    flags: List[str] = []
    extra_sources: List[Path] = []
    has_flags = False

    with open(src_path, "r", encoding="utf-8", errors="replace") as f:
        for idx, line in enumerate(f):
            if idx >= 25:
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

    has_explicit_std = any(f.startswith("-std=") for f in flags)
    if default_std is not None:
        if not has_flags:
            flags = [default_std]
        elif not has_explicit_std:
            flags = [default_std] + flags

    return flags, extra_sources, has_explicit_std


def load_excluded_set(dir_path: Path) -> set:
    excl_file = dir_path / "excluded_non_standard.txt"
    excluded = set()
    if not excl_file.exists():
        return excluded
    with open(excl_file, "r", encoding="utf-8") as f:
        for line in f:
            s = line.split("#", 1)[0].strip()
            if s:
                excluded.add(s)
    return excluded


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


def discover_suite(suite: str) -> List[TestCase]:
    cases: List[TestCase] = []

    if suite == "existing":
        cases.append(
            TestCase(
                suite="existing",
                rel_path="c99_torture.c",
                src_path=TESTS_DIR / "c99_torture.c",
                kind="exec",
                include_dirs=[TESTS_DIR],
            )
        )
        cases.append(
            TestCase(
                suite="existing",
                rel_path="kernel_features_test.c",
                src_path=TESTS_DIR / "kernel_features_test.c",
                kind="exec",
                include_dirs=[TESTS_DIR],
                # Dead branch elimination for __compiletime_assert_999 without inlining test_kernel_builtins
                extra_flags_gcc=["-O1", "-fno-inline", "-funsigned-char"],
                extra_flags_gpucc=["-D__GNUC__=13", "-funsigned-char"],
            )
        )
        cases.append(
            TestCase(
                suite="existing",
                rel_path="asm_torture.c",
                src_path=TESTS_DIR / "asm_torture.c",
                kind="exec",
                include_dirs=[TESTS_DIR],
            )
        )
        return [c for c in cases if c.src_path.exists()]

    if suite == "c-testsuite":
        ct_dir = CONF_DIR / "c-testsuite"
        if not ct_dir.is_dir():
            return []
        excluded = load_excluded_set(ct_dir)
        for src in sorted(ct_dir.glob("*.c")):
            if src.name in excluded:
                continue
            exp = Path(str(src) + ".expected")
            cases.append(
                TestCase(
                    suite="c-testsuite",
                    rel_path=src.name,
                    src_path=src,
                    kind="exec",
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
        for src in sorted(gt_dir.glob("*.c")):
            if src.name in excluded:
                continue
            cases.append(
                TestCase(
                    suite="gcc-torture",
                    rel_path=src.name,
                    src_path=src,
                    kind="exec",
                    include_dirs=[gt_dir],
                )
            )
        return cases

    if suite == "preprocessor":
        if not PP_DIR.is_dir():
            return []
        for src in sorted(PP_DIR.glob("*.c")):
            cases.append(
                TestCase(
                    suite="preprocessor",
                    rel_path=src.name,
                    src_path=src,
                    kind="preprocessor",
                    include_dirs=[PP_DIR],
                )
            )
        return cases

    if suite == "snapshots":
        if not SNAP_DIR.is_dir():
            return []
        for src in sorted(SNAP_DIR.rglob("*.c")):
            rel = src.relative_to(SNAP_DIR).as_posix()
            cases.append(
                TestCase(
                    suite="snapshots",
                    rel_path=rel,
                    src_path=src,
                    kind="snapshot",
                    include_dirs=[src.parent],
                )
            )
        return cases

    if suite == "c11-c23":
        if not C11_C23_DIR.is_dir():
            return []
        for src in sorted(C11_C23_DIR.rglob("*.c")):
            rel_parts = src.relative_to(C11_C23_DIR).parts
            if "helpers" in rel_parts or src.name.endswith("_helper.c"):
                continue
            flags, extra_sources, has_explicit_std = parse_test_directives(src, default_std="-std=c17")
            rel = src.relative_to(C11_C23_DIR).as_posix()
            cases.append(
                TestCase(
                    suite="c11-c23",
                    rel_path=rel,
                    src_path=src,
                    kind="exec",
                    include_dirs=[src.parent, C11_C23_DIR],
                    extra_sources=extra_sources,
                    per_file_flags=flags,
                    has_explicit_std=has_explicit_std,
                )
            )
        return cases

    if suite == "smoke":
        out: List[TestCase] = []
        out.extend(discover_suite("existing"))
        out.extend(discover_suite("snapshots"))
        out.extend(discover_suite("preprocessor")[:12])
        out.extend(discover_suite("c-testsuite")[:24])
        out.extend(discover_suite("c11-c23")[:16])
        out.extend(discover_suite("gcc-torture")[:24])
        return out

    if suite == "all":
        out = []
        for sub in ("existing", "snapshots", "preprocessor", "c-testsuite", "c11-c23", "gcc-torture"):
            out.extend(discover_suite(sub))
        return out

    raise ValueError(f"Unknown suite: {suite}")


# ---------------------------------------------------------------------------
# Compiler Invocation Helpers
# ---------------------------------------------------------------------------

def is_gpucc(compiler: str) -> bool:
    return compiler in ("gpucc", "gpucc-client")


_GCC_LT14_CACHE: Dict[str, bool] = {}
_GCC_CACHE_LOCK = threading.Lock()


def is_gcc_lt_14(gcc_bin: str) -> bool:
    """Return True if gcc_bin is GCC with major version < 14 (requires -std=c2x instead of -std=c23)."""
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


def normalize_std_flag(std_opt: Optional[str]) -> Optional[str]:
    if not std_opt:
        return None
    s = std_opt.strip()
    if not s:
        return None
    return s if s.startswith("-std=") else f"-std={s}"


def normalize_opt_flag(opt_raw: Optional[str]) -> Optional[str]:
    if not opt_raw:
        return None
    s = opt_raw.strip()
    if not s:
        return None
    if s.startswith("-O"):
        lvl = s[2:]
    elif s.startswith("O") or s.startswith("o"):
        lvl = s[1:]
    elif s in ("0", "1", "2", "3", "s", "g", "z", "fast"):
        lvl = s
    else:
        raise ValueError(f"Invalid optimization flag '{opt_raw}' (expected e.g. -O2, O0, O1, O2, O3, Os, Ofast)")
    if lvl not in ("0", "1", "2", "3", "s", "g", "z", "fast"):
        raise ValueError(f"Unsupported optimization level '{opt_raw}'")
    return f"-O{lvl}"


def parse_opt_matrix_csv(csv_raw: Optional[str]) -> List[str]:
    if not csv_raw or not csv_raw.strip():
        return []
    out: List[str] = []
    for part in csv_raw.split(","):
        p = part.strip()
        if not p:
            continue
        fl = normalize_opt_flag(p)
        if fl and fl not in out:
            out.append(fl)
    if not out:
        raise ValueError("--opt-matrix requires at least one optimization level")
    return out


def translate_flags_for_compiler(
    flags: Sequence[str], compiler: str, compiler_bin: str
) -> List[str]:
    """Translate -std=c23/-std=gnu23 -> -std=c2x/-std=gnu2x ONLY when running gcc < 14."""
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


def effective_case_flags(
    tc: TestCase,
    compiler: str,
    compiler_bin: str,
    cli_std_flag: Optional[str] = None,
    cli_opt_flag: Optional[str] = None,
) -> List[str]:
    """Compute per-test effective flags for `compiler`, honoring // FLAGS:, --std, and --opt."""
    base = list(tc.extra_flags_gpucc if is_gpucc(compiler) else tc.extra_flags_gcc)
    pf = list(tc.per_file_flags)
    if cli_std_flag and not tc.has_explicit_std:
        pf = [cli_std_flag] + [f for f in pf if not f.startswith("-std=")]
    combined = base + pf
    if cli_opt_flag:
        combined.append(cli_opt_flag)
    return translate_flags_for_compiler(combined, compiler, compiler_bin)


def build_compiler_env(
    compiler: str,
    timeout_ms: int,
    daemon_sock: Optional[str] = None,
    extra_env: Optional[Dict[str, str]] = None,
) -> Dict[str, str]:
    env = os.environ.copy()
    if is_gpucc(compiler):
        env["GPUCC_TIMEOUT_MS"] = str(timeout_ms)
        if daemon_sock:
            env["GPUCC_DAEMON_SOCK"] = daemon_sock
    if extra_env:
        env.update(extra_env)
    return env


def build_compile_cmd(
    compiler: str,
    compiler_bin: str,
    src_path: Union[Path, Sequence[Path]],
    out_path: str,
    include_dirs: Sequence[Path],
    compile_only: bool = False,
    verify: bool = False,
    timeout_ms: int = 10000,
    daemon_sock: Optional[str] = None,
    extra_flags: Sequence[str] = (),
    link_math: bool = True,
) -> List[str]:
    sources: List[Path] = [src_path] if isinstance(src_path, Path) else list(src_path)
    eff_flags = translate_flags_for_compiler(extra_flags, compiler, compiler_bin)
    has_pthread = "-pthread" in eff_flags or "-lpthread" in eff_flags
    has_std = any(f.startswith("-std=") for f in eff_flags)

    cmd: List[str] = [compiler_bin]
    if is_gpucc(compiler):
        if compiler == "gpucc-client" and daemon_sock:
            cmd.extend(["--daemon-sock", daemon_sock])
        cmd.extend(["--timeout-ms", str(timeout_ms)])
        if verify:
            cmd.append("--verify")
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
        # Default -O0 unless caller supplied an explicit -O* flag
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


def build_pp_cmd(
    compiler: str,
    compiler_bin: str,
    src_path: Path,
    include_dirs: Sequence[Path],
    timeout_ms: int = 10000,
    daemon_sock: Optional[str] = None,
    strip_linemarkers_flag: bool = False,
    extra_flags: Sequence[str] = (),
) -> List[str]:
    eff_flags = translate_flags_for_compiler(extra_flags, compiler, compiler_bin)
    has_std = any(f.startswith("-std=") for f in eff_flags)
    cmd: List[str] = [compiler_bin]
    if is_gpucc(compiler):
        if compiler == "gpucc-client" and daemon_sock:
            cmd.extend(["--daemon-sock", daemon_sock])
        cmd.extend(["--timeout-ms", str(timeout_ms)])
        for inc in include_dirs:
            cmd.append(f"-I{inc}")
        cmd.extend(eff_flags)
        cmd.extend(["-E", str(src_path)])
    else:
        if not has_std:
            cmd.append("-std=c99")
        cmd.extend(eff_flags)
        cmd.append("-E")
        if strip_linemarkers_flag:
            cmd.append("-P")
        for inc in include_dirs:
            cmd.append(f"-I{inc}")
        cmd.append(str(src_path))
    return cmd


# ---------------------------------------------------------------------------
# Per-Test Execution Engine
# ---------------------------------------------------------------------------

@dataclass
class TestResult:
    test_id: str
    suite: str
    status: str  # PASS, FAIL, XFAIL, XPASS, TIMEOUT, SKIP
    category: str = ""
    reason: str = ""
    elapsed_s: float = 0.0


def run_gcc_reference(
    tc: TestCase,
    td: str,
    compile_timeout: float,
    exec_timeout: float,
    cli_std_flag: Optional[str] = None,
) -> Tuple[bool, int, bytes, str]:
    ref_bin = os.path.join(td, "ref_gcc.out")
    ref_run_dir = os.path.join(td, "ref_run")
    os.makedirs(ref_run_dir, exist_ok=True)
    all_sources = [tc.src_path] + list(tc.extra_sources)
    ref_flags = effective_case_flags(tc, "gcc", "gcc", cli_std_flag)
    cmd = build_compile_cmd(
        "gcc",
        "gcc",
        all_sources,
        ref_bin,
        tc.include_dirs,
        extra_flags=ref_flags,
    )
    cr = run_proc(cmd, timeout=compile_timeout)
    if cr.timed_out:
        return False, -9, b"", "gcc reference compile timeout"
    if cr.returncode != 0:
        return False, cr.returncode, b"", f"gcc reference compile fail: {first_err_line(cr.stderr)}"
    rr = run_proc([ref_bin], timeout=exec_timeout, cwd=ref_run_dir)
    if rr.timed_out:
        return False, -9, b"", "gcc reference exec timeout"
    return True, rr.returncode, rr.stdout, ""


def execute_single_test(
    tc: TestCase,
    compiler: str,
    compiler_bin: str,
    compile_timeout: float,
    exec_timeout: float,
    verify: bool,
    pp_mode: str,
    daemon_pool: Optional["DaemonPool"] = None,
    extra_env: Optional[Dict[str, str]] = None,
    cli_std_flag: Optional[str] = None,
    cli_opt_flag: Optional[str] = None,
) -> Tuple[str, str, str, float]:
    """
    Returns (raw_status, category, reason, elapsed_s)
    where raw_status is one of: PASS, FAIL, TIMEOUT, SKIP.
    """
    t0 = time.monotonic()
    # Set gpucc internal --timeout-ms below outer Python timeout so
    # gpucc-client's daemon auto-kill recovery (exit 124) triggers cleanly first.
    timeout_ms = max(1000, int(max(1.0, compile_timeout - 3.0) * 1000))
    dut_flags = effective_case_flags(tc, compiler, compiler_bin, cli_std_flag, cli_opt_flag=cli_opt_flag)
    ref_gcc_flags = effective_case_flags(tc, "gcc", "gcc", cli_std_flag)

    def run_compiler_proc(cmd_builder, timeout_s: float) -> ProcResult:
        sock = daemon_pool.acquire() if daemon_pool is not None else None
        try:
            env = build_compiler_env(compiler, timeout_ms, daemon_sock=sock, extra_env=extra_env)
            cmd = cmd_builder(sock)
            res = run_proc(cmd, timeout=timeout_s, env=env)
            if (res.timed_out or (is_gpucc(compiler) and res.returncode == 124)) and daemon_pool is not None:
                daemon_pool.reset_socket(sock)
            return res
        finally:
            if daemon_pool is not None:
                daemon_pool.release(sock)

    with tempfile.TemporaryDirectory(prefix="gpucc_phase1_t_") as td:
        # ------------------------------------------------------------------
        # 1. Stage-isolated Snapshot tests
        # ------------------------------------------------------------------
        if tc.kind == "snapshot":
            try:
                spec = parse_snapshot_spec(tc.src_path)
            except Exception as exc:
                return "FAIL", "SNAPSHOT_SPEC", str(exc), time.monotonic() - t0

            if spec.mode in ("tokens", "ir") and not is_gpucc(compiler):
                return "SKIP", "GPUCC_ONLY", f"snapshot mode '{spec.mode}' requires gpucc", time.monotonic() - t0

            if spec.mode == "pp":
                r = run_compiler_proc(
                    lambda sock: build_pp_cmd(
                        compiler,
                        compiler_bin,
                        tc.src_path,
                        tc.include_dirs,
                        timeout_ms=timeout_ms,
                        daemon_sock=sock,
                        strip_linemarkers_flag=False,
                        extra_flags=dut_flags,
                    ),
                    compile_timeout,
                )
                if r.timed_out or (is_gpucc(compiler) and r.returncode == 124):
                    return "TIMEOUT", "TIMEOUT", "pp snapshot timeout", time.monotonic() - t0
                if r.returncode != 0:
                    return "FAIL", "PP_FAIL", f"exit {r.returncode}: {first_err_line(r.stderr)}", time.monotonic() - t0
                out_text = r.stdout.decode("utf-8", "replace")

            elif spec.mode in ("tokens", "ir"):
                flag = "--dump-tokens" if spec.mode == "tokens" else "--dump-ir"

                def _tok_ir_cmd(sock: Optional[str]) -> List[str]:
                    c = [compiler_bin]
                    if compiler == "gpucc-client" and sock:
                        c.extend(["--daemon-sock", sock])
                    c.extend(["--timeout-ms", str(timeout_ms), flag])
                    for inc in tc.include_dirs:
                        c.append(f"-I{inc}")
                    c.extend(dut_flags)
                    c.append(str(tc.src_path))
                    return c

                r = run_compiler_proc(_tok_ir_cmd, compile_timeout)
                if r.timed_out or (is_gpucc(compiler) and r.returncode == 124):
                    return "TIMEOUT", "TIMEOUT", f"{spec.mode} snapshot timeout", time.monotonic() - t0
                if r.returncode != 0:
                    return "FAIL", f"{spec.mode.upper()}_FAIL", f"exit {r.returncode}: {first_err_line(r.stderr)}", time.monotonic() - t0
                out_text = r.stdout.decode("utf-8", "replace") + "\n" + r.stderr.decode("utf-8", "replace")

            elif spec.mode == "objdump":
                obj_path = os.path.join(td, "snap.o")
                r = run_compiler_proc(
                    lambda sock: build_compile_cmd(
                        compiler,
                        compiler_bin,
                        tc.src_path,
                        obj_path,
                        tc.include_dirs,
                        compile_only=True,
                        verify=verify,
                        timeout_ms=timeout_ms,
                        daemon_sock=sock,
                        extra_flags=dut_flags,
                        link_math=False,
                    ),
                    compile_timeout,
                )
                if r.timed_out or (is_gpucc(compiler) and r.returncode == 124):
                    return "TIMEOUT", "TIMEOUT", "objdump compile timeout", time.monotonic() - t0
                if r.returncode != 0:
                    cat, msg = classify_compile_failure(r.returncode, r.stdout, r.stderr, verify)
                    return "FAIL", cat, msg, time.monotonic() - t0
                re_res = run_proc(["readelf", "-SWs", "-r", obj_path], timeout=5.0)
                od_res = run_proc(["objdump", "-d", obj_path], timeout=5.0)
                if re_res.returncode != 0 or od_res.returncode != 0:
                    return "FAIL", "ELF_CORRUPT", f"readelf/objdump failed: {first_err_line(re_res.stderr or od_res.stderr)}", time.monotonic() - t0
                out_text = (
                    re_res.stdout.decode("utf-8", "replace")
                    + "\n"
                    + od_res.stdout.decode("utf-8", "replace")
                )
            else:
                return "FAIL", "SNAPSHOT_SPEC", f"unsupported mode '{spec.mode}'", time.monotonic() - t0

            fc_err = run_filecheck(spec, out_text)
            if fc_err:
                return "FAIL", "SNAPSHOT_FAIL", fc_err, time.monotonic() - t0
            return "PASS", "", "", time.monotonic() - t0

        # ------------------------------------------------------------------
        # 2. Preprocessor Torture Suite (pp-diff AND/OR compile-run)
        # ------------------------------------------------------------------
        if tc.kind == "preprocessor" and pp_mode in ("both", "diff"):
            ref_cmd = build_pp_cmd(
                "gcc", "gcc", tc.src_path, tc.include_dirs, strip_linemarkers_flag=True, extra_flags=ref_gcc_flags
            )
            ref_r = run_proc(ref_cmd, timeout=compile_timeout)
            if ref_r.timed_out or ref_r.returncode != 0:
                return "FAIL", "REF_PP_FAIL", f"gcc -E -P failed: {first_err_line(ref_r.stderr)}", time.monotonic() - t0

            if compiler == "gcc":
                dut_r = run_compiler_proc(
                    lambda sock: build_pp_cmd(
                        "gcc", compiler_bin, tc.src_path, tc.include_dirs, strip_linemarkers_flag=False, extra_flags=dut_flags
                    ),
                    compile_timeout,
                )
            else:
                dut_r = run_compiler_proc(
                    lambda sock: build_pp_cmd(
                        compiler,
                        compiler_bin,
                        tc.src_path,
                        tc.include_dirs,
                        timeout_ms=timeout_ms,
                        daemon_sock=sock,
                        strip_linemarkers_flag=False,
                        extra_flags=dut_flags,
                    ),
                    compile_timeout,
                )
            if dut_r.timed_out or (is_gpucc(compiler) and dut_r.returncode == 124):
                return "TIMEOUT", "TIMEOUT", "preprocessor -E timeout", time.monotonic() - t0
            if dut_r.returncode != 0:
                return "FAIL", "PP_FAIL", f"-E exit {dut_r.returncode}: {first_err_line(dut_r.stderr)}", time.monotonic() - t0

            diff_msg = diff_pp_tokens(
                dut_r.stdout.decode("utf-8", "replace"),
                ref_r.stdout.decode("utf-8", "replace"),
            )
            if diff_msg:
                return "FAIL", "PP_DIFF", diff_msg, time.monotonic() - t0

            if pp_mode == "diff":
                return "PASS", "", "", time.monotonic() - t0

        # ------------------------------------------------------------------
        # 3. Compile & Differential Execution Oracle
        # ------------------------------------------------------------------
        all_sources = [tc.src_path] + list(tc.extra_sources)
        for src in all_sources:
            if not src.exists():
                return "FAIL", "MISSING_SOURCE", f"missing source file: {src}", time.monotonic() - t0

        dut_bin = os.path.join(td, "dut.out")
        dut_run_dir = os.path.join(td, "dut_run")
        os.makedirs(dut_run_dir, exist_ok=True)
        cr = run_compiler_proc(
            lambda sock: build_compile_cmd(
                compiler,
                compiler_bin,
                all_sources,
                dut_bin,
                tc.include_dirs,
                compile_only=False,
                verify=verify,
                timeout_ms=timeout_ms,
                daemon_sock=sock,
                extra_flags=dut_flags,
            ),
            compile_timeout,
        )
        if cr.timed_out or (is_gpucc(compiler) and cr.returncode == 124):
            return "TIMEOUT", "TIMEOUT", "compile timeout", time.monotonic() - t0
        if cr.returncode != 0:
            cat, msg = classify_compile_failure(cr.returncode, cr.stdout, cr.stderr, verify)
            return "FAIL", cat, msg, time.monotonic() - t0
        if not os.path.exists(dut_bin):
            return "FAIL", "COMPILE_FAIL", "compiler exited 0 but produced no output binary", time.monotonic() - t0

        rr = run_proc([dut_bin], timeout=exec_timeout, cwd=dut_run_dir)
        if rr.timed_out:
            return "TIMEOUT", "TIMEOUT", "execution timeout", time.monotonic() - t0
        if rr.returncode < 0:
            return (
                "FAIL",
                "RUNTIME_CRASH",
                f"killed by {format_signal_name(rr.returncode)} (exit {rr.returncode})",
                time.monotonic() - t0,
            )

        # Check .expected file if present (c-testsuite)
        if tc.expected_stdout_path is not None and tc.expected_stdout_path.exists():
            expected_bytes = tc.expected_stdout_path.read_bytes()
            if rr.stdout != expected_bytes:
                return (
                    "FAIL",
                    "RUNTIME_MISMATCH",
                    f"stdout mismatch vs .expected (got {len(rr.stdout)}B vs exp {len(expected_bytes)}B)",
                    time.monotonic() - t0,
                )

        # Differential check against gcc golden reference
        if compiler == "gcc":
            if rr.returncode != 0:
                return "FAIL", "RUNTIME_MISMATCH", f"exit code {rr.returncode}", time.monotonic() - t0
            return "PASS", "", "", time.monotonic() - t0

        ok_ref, ref_rc, ref_out, ref_err = run_gcc_reference(
            tc, td, compile_timeout, exec_timeout, cli_std_flag=cli_std_flag
        )
        if not ok_ref:
            return "FAIL", "REF_FAIL", ref_err, time.monotonic() - t0
        if rr.returncode != ref_rc:
            return (
                "FAIL",
                "RUNTIME_MISMATCH",
                f"exit code {rr.returncode} != gcc ref {ref_rc}",
                time.monotonic() - t0,
            )
        if rr.stdout != ref_out:
            return (
                "FAIL",
                "RUNTIME_MISMATCH",
                f"stdout ({len(rr.stdout)}B) != gcc ref ({len(ref_out)}B)",
                time.monotonic() - t0,
            )
        return "PASS", "", "", time.monotonic() - t0


# ---------------------------------------------------------------------------
# Daemon Pool Manager for gpucc-client
# ---------------------------------------------------------------------------

class DaemonPool:
    """
    Manages gpucc-client daemon sockets (default 1 shared daemon = ~7.25 GB VRAM
    so 24 GB GPUs never OOM) and caps concurrent cold gpucc invocations to avoid
    VRAM exhaustion while CPU reference compiles and test executions run in parallel.
    """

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
                sock = f"/tmp/gpucc_runner_{pid}_{wid}.sock"
                self.sockets.append(sock)
                self.pool.put(sock)
        elif compiler == "gpucc":
            # Cap concurrent cold gpucc processes to num_daemons (default 1) to stay VRAM-safe
            nd = max(1, min(num_daemons, jobs))
            for _ in range(nd):
                self.pool.put(None)
        else:
            for _ in range(jobs):
                self.pool.put(None)

    def prewarm(self) -> None:
        """Start each daemon sequentially before timing tests so cold CUDA init never causes spurious timeouts."""
        if not self.enabled:
            return
        with tempfile.TemporaryDirectory(prefix="gpucc_phase1_warm_") as td:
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
        """Best-effort cleanup of a daemon socket after an unexpected timeout."""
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
                run_proc(
                    [self.compiler_bin, "--daemon-stop", "--daemon-sock", sock],
                    timeout=5.0,
                )
            except Exception:
                pass
            try:
                for sp in (sock, f"{sock}.lock"):
                    if os.path.exists(sp):
                        os.unlink(sp)
            except OSError:
                pass


# ---------------------------------------------------------------------------
# Multi-Optimization Equivalence Matrix (--opt-matrix)
# ---------------------------------------------------------------------------

def execute_opt_matrix_test(
    tc: TestCase,
    compiler: str,
    compiler_bin: str,
    opt_levels: Sequence[str],
    compile_timeout: float,
    exec_timeout: float,
    verify: bool,
    pp_mode: str,
    daemon_pool: Optional[DaemonPool] = None,
    cli_std_flag: Optional[str] = None,
) -> Tuple[str, str, str, float, Dict[str, str]]:
    """
    Compile and execute `tc` across every optimization level in `opt_levels`
    and verify identical pass/output equivalence across all levels (plus gcc golden).
    Returns (raw_status, category, reason, elapsed_s, per_opt_status).
    """
    t0 = time.monotonic()
    if tc.kind == "snapshot":
        return "SKIP", "OPT_MATRIX_EXEC_ONLY", "snapshot skipped in --opt-matrix", 0.0, {}

    timeout_ms = max(1000, int(max(1.0, compile_timeout - 3.0) * 1000))
    ref_gcc_flags = effective_case_flags(tc, "gcc", "gcc", cli_std_flag)

    def run_compiler_proc(cmd_builder, timeout_s: float) -> ProcResult:
        sock = daemon_pool.acquire() if daemon_pool is not None else None
        try:
            env = build_compiler_env(compiler, timeout_ms, daemon_sock=sock)
            cmd = cmd_builder(sock)
            res = run_proc(cmd, timeout=timeout_s, env=env)
            if (res.timed_out or (is_gpucc(compiler) and res.returncode == 124)) and daemon_pool is not None:
                daemon_pool.reset_socket(sock)
            return res
        finally:
            if daemon_pool is not None:
                daemon_pool.release(sock)

    all_sources = [tc.src_path] + list(tc.extra_sources)
    for src in all_sources:
        if not src.exists():
            return (
                "FAIL",
                "MISSING_SOURCE",
                f"missing source file: {src}",
                time.monotonic() - t0,
                {fl: "MISSING_SOURCE" for fl in opt_levels},
            )

    with tempfile.TemporaryDirectory(prefix="gpucc_opt_mat_") as td:
        if tc.kind == "preprocessor" and pp_mode in ("both", "diff"):
            ref_cmd = build_pp_cmd(
                "gcc", "gcc", tc.src_path, tc.include_dirs, strip_linemarkers_flag=True, extra_flags=ref_gcc_flags
            )
            ref_r = run_proc(ref_cmd, timeout=compile_timeout)
            if ref_r.timed_out or ref_r.returncode != 0:
                return "FAIL", "REF_PP_FAIL", f"gcc -E -P failed: {first_err_line(ref_r.stderr)}", time.monotonic() - t0, {}
            dut_pp_flags = effective_case_flags(tc, compiler, compiler_bin, cli_std_flag)
            dut_r = run_compiler_proc(
                lambda sock: build_pp_cmd(
                    compiler,
                    compiler_bin,
                    tc.src_path,
                    tc.include_dirs,
                    timeout_ms=timeout_ms,
                    daemon_sock=sock,
                    strip_linemarkers_flag=False,
                    extra_flags=dut_pp_flags,
                ),
                compile_timeout,
            )
            if dut_r.timed_out or (is_gpucc(compiler) and dut_r.returncode == 124):
                return "TIMEOUT", "TIMEOUT", "preprocessor -E timeout", time.monotonic() - t0, {}
            if dut_r.returncode != 0:
                return "FAIL", "PP_FAIL", f"-E exit {dut_r.returncode}: {first_err_line(dut_r.stderr)}", time.monotonic() - t0, {}
            diff_msg = diff_pp_tokens(
                dut_r.stdout.decode("utf-8", "replace"),
                ref_r.stdout.decode("utf-8", "replace"),
            )
            if diff_msg:
                return "FAIL", "PP_DIFF", diff_msg, time.monotonic() - t0, {}
            if pp_mode == "diff":
                return "PASS", "", "", time.monotonic() - t0, {fl: "PASS" for fl in opt_levels}

        ref_rc: Optional[int] = None
        ref_out: Optional[bytes] = None
        if compiler != "gcc":
            ok_ref, g_rc, g_out, g_err = run_gcc_reference(
                tc, td, compile_timeout, exec_timeout, cli_std_flag=cli_std_flag
            )
            if not ok_ref:
                return "FAIL", "REF_FAIL", g_err, time.monotonic() - t0, {fl: "REF_FAIL" for fl in opt_levels}
            ref_rc = g_rc
            ref_out = g_out

        expected_bytes: Optional[bytes] = None
        if tc.expected_stdout_path is not None and tc.expected_stdout_path.exists():
            expected_bytes = tc.expected_stdout_path.read_bytes()

        per_opt: Dict[str, str] = {}
        first_lvl_rc: Optional[int] = None
        first_lvl_out: Optional[bytes] = None
        fail_status = ""
        fail_cat = ""
        fail_reason = ""

        for opt_fl in opt_levels:
            lbl = opt_fl[1:] if opt_fl.startswith("-") else opt_fl
            lvl_flags = effective_case_flags(
                tc, compiler, compiler_bin, cli_std_flag=cli_std_flag, cli_opt_flag=opt_fl
            )
            dut_bin = os.path.join(td, f"dut_{lbl}.out")
            dut_run = os.path.join(td, f"run_{lbl}")
            os.makedirs(dut_run, exist_ok=True)

            cr = run_compiler_proc(
                lambda sock, f=lvl_flags, o=dut_bin: build_compile_cmd(
                    compiler,
                    compiler_bin,
                    all_sources,
                    o,
                    tc.include_dirs,
                    compile_only=False,
                    verify=verify,
                    timeout_ms=timeout_ms,
                    daemon_sock=sock,
                    extra_flags=f,
                ),
                compile_timeout,
            )
            if cr.timed_out or (is_gpucc(compiler) and cr.returncode == 124):
                per_opt[opt_fl] = "TIMEOUT"
                if not fail_status:
                    fail_status = "TIMEOUT"
                    fail_cat = f"TIMEOUT@{opt_fl}"
                    fail_reason = f"{opt_fl}: compile timeout"
                continue
            if cr.returncode != 0 or not os.path.exists(dut_bin):
                cat, msg = classify_compile_failure(cr.returncode, cr.stdout, cr.stderr, verify)
                per_opt[opt_fl] = cat
                if not fail_status:
                    fail_status = "FAIL"
                    fail_cat = f"{cat}@{opt_fl}"
                    fail_reason = f"{opt_fl}: {msg}"
                continue

            rr = run_proc([dut_bin], timeout=exec_timeout, cwd=dut_run)
            if rr.timed_out:
                per_opt[opt_fl] = "TIMEOUT"
                if not fail_status:
                    fail_status = "TIMEOUT"
                    fail_cat = f"TIMEOUT@{opt_fl}"
                    fail_reason = f"{opt_fl}: execution timeout"
                continue
            if rr.returncode < 0:
                per_opt[opt_fl] = "RUNTIME_CRASH"
                if not fail_status:
                    fail_status = "FAIL"
                    fail_cat = f"RUNTIME_CRASH@{opt_fl}"
                    fail_reason = f"{opt_fl}: killed by {format_signal_name(rr.returncode)}"
                continue

            if expected_bytes is not None and rr.stdout != expected_bytes:
                per_opt[opt_fl] = "RUNTIME_MISMATCH"
                if not fail_status:
                    fail_status = "FAIL"
                    fail_cat = f"RUNTIME_MISMATCH@{opt_fl}"
                    fail_reason = f"{opt_fl}: stdout ({len(rr.stdout)}B) != .expected ({len(expected_bytes)}B)"
                continue

            if ref_rc is not None and ref_out is not None:
                if rr.returncode != ref_rc or rr.stdout != ref_out:
                    per_opt[opt_fl] = "RUNTIME_MISMATCH"
                    if not fail_status:
                        fail_status = "FAIL"
                        fail_cat = f"RUNTIME_MISMATCH@{opt_fl}"
                        fail_reason = (
                            f"{opt_fl}: (rc={rr.returncode}, {len(rr.stdout)}B) "
                            f"!= gcc ref (rc={ref_rc}, {len(ref_out)}B)"
                        )
                    continue
            else:
                if rr.returncode != 0:
                    per_opt[opt_fl] = "RUNTIME_MISMATCH"
                    if not fail_status:
                        fail_status = "FAIL"
                        fail_cat = f"RUNTIME_MISMATCH@{opt_fl}"
                        fail_reason = f"{opt_fl}: exit code {rr.returncode}"
                    continue

            if first_lvl_rc is None:
                first_lvl_rc = rr.returncode
                first_lvl_out = rr.stdout
            elif rr.returncode != first_lvl_rc or rr.stdout != first_lvl_out:
                per_opt[opt_fl] = "OPT_EQUIV_MISMATCH"
                if not fail_status:
                    fail_status = "FAIL"
                    fail_cat = f"OPT_EQUIV_MISMATCH@{opt_fl}"
                    fail_reason = f"{opt_fl}: output differed from {opt_levels[0]}"
                continue

            per_opt[opt_fl] = "PASS"

        if fail_status:
            return fail_status, fail_cat, fail_reason, time.monotonic() - t0, per_opt
        return "PASS", "", "", time.monotonic() - t0, per_opt


# ---------------------------------------------------------------------------
# Mode-Equivalence Oracle (--check-equivalence)
# ---------------------------------------------------------------------------

def run_mode_equivalence(
    cases: List[TestCase],
    compiler: str,
    compiler_bin: str,
    jobs: int,
    compile_timeout: float,
    exec_timeout: float,
    verify: bool,
    verbose: bool,
    cli_std_flag: Optional[str] = None,
) -> Tuple[List[TestResult], float]:
    """
    Compare execution results across compilation modes:
      - For gpucc / gpucc-client:
          1. cold standalone gpucc
          2. warm gpucc-client daemon
          3. multi-TU wave batch (gpucc --outdir <dir> -c f1..fN, chunk >=16 for Multi-PCH) + host link
          4. GPUCC_NO_PCH=1
          5. GPUCC_ENABLE_LEAN=1
      - For gcc / clang:
          1. single-file compile+link (-O0)
          2. multi-file -c batch into outdir + individual host link
          3. single-file compile+link (-O1)
    """
    t0 = time.monotonic()
    exec_cases = [c for c in cases if c.kind in ("exec", "preprocessor")]
    if not exec_cases:
        return [], 0.0

    results: List[TestResult] = []
    timeout_ms = int(compile_timeout * 1000)

    if is_gpucc(compiler):
        gpucc_bin = compiler_bin if compiler == "gpucc" else DEFAULT_BINS["gpucc"]
        client_bin = compiler_bin if compiler == "gpucc-client" else DEFAULT_BINS["gpucc-client"]
        equiv_sock = f"/tmp/gpucc_equiv_{os.getpid()}.sock"
        timeout_ms = max(1000, int(max(1.0, compile_timeout - 3.0) * 1000))

        def run_gpu_oom_safe(cmd: Sequence[str], timeout_s: float, env: Dict[str, str]) -> ProcResult:
            """Retry transiently on external multi-tenant CUDA OOM so shared-GPU runs never flake."""
            for attempt in range(18):
                r = run_proc(cmd, timeout=timeout_s, env=env)
                combined = (r.stderr + r.stdout).lower()
                if r.returncode != 0 and (
                    b"out of memory" in combined or b"cannot connect to daemon" in combined
                ):
                    time.sleep(5.0)
                    continue
                return r
            return r

        # Group cases by effective GPU compile flags so per-file // FLAGS: (-std=c11, -std=c23, -pthread, etc.)
        # are honored cleanly inside Multi-TU wave batches!
        flag_groups: Dict[Tuple[str, ...], List[TestCase]] = {}
        for tc in exec_cases:
            fkey = tuple(effective_case_flags(tc, "gpucc", gpucc_bin, cli_std_flag))
            flag_groups.setdefault(fkey, []).append(tc)

        # Phase A (VRAM-safe: 1 GPU process at a time): Multi-TU wave batch compile (waves of 20 files -> Multi-PCH!)
        batch_results: Dict[str, Tuple[bool, int, bytes, str]] = {}
        with tempfile.TemporaryDirectory(prefix="gpucc_phase1_equiv_batch_") as btd:
            chunk_size = 20
            wave_counter = 0
            for fkey, grp_cases in flag_groups.items():
                grp_flags = list(fkey)
                has_pthread = "-pthread" in grp_flags or "-lpthread" in grp_flags
                for start in range(0, len(grp_cases), chunk_size):
                    chunk = grp_cases[start : start + chunk_size]
                    out_dir = os.path.join(btd, f"wave_{wave_counter}")
                    wave_counter += 1
                    os.makedirs(out_dir, exist_ok=True)

                    # Expand each TestCase's primary source + extra_sources into the batch -c list
                    wave_srcs: List[Path] = []
                    case_src_indices: List[List[int]] = []
                    for tc in chunk:
                        idxs: List[int] = []
                        for sp in [tc.src_path] + list(tc.extra_sources):
                            idxs.append(len(wave_srcs))
                            wave_srcs.append(sp)
                        case_src_indices.append(idxs)

                    cmd = [gpucc_bin, "--timeout-ms", str(timeout_ms)]
                    if verify:
                        cmd.append("--verify")
                    inc_seen = set()
                    for tc in chunk:
                        for inc in tc.include_dirs:
                            s_inc = str(inc)
                            if s_inc not in inc_seen:
                                inc_seen.add(s_inc)
                                cmd.append(f"-I{s_inc}")
                    cmd.extend(grp_flags)
                    cmd.extend(["--outdir", out_dir, "-c"])
                    for sp in wave_srcs:
                        cmd.append(str(sp))
                    env = build_compiler_env("gpucc", timeout_ms)
                    br = run_gpu_oom_safe(cmd, timeout_s=max(compile_timeout * 2.0, 30.0), env=env)
                    if br.timed_out or br.returncode != 0:
                        msg = "batch compile timeout" if br.timed_out else f"batch exit {br.returncode}: {first_err_line(br.stderr)}"
                        for tc in chunk:
                            batch_results[tc.test_id] = (False, -1, b"", msg)
                        continue

                    stems = [sp.stem for sp in wave_srcs]
                    has_dup = len(set(stems)) != len(stems)
                    for idx, tc in enumerate(chunk):
                        obj_paths: List[str] = []
                        missing_obj: Optional[str] = None
                        for s_idx in case_src_indices[idx]:
                            sp = wave_srcs[s_idx]
                            obj_name = f"{s_idx:04d}_{sp.stem}.o" if has_dup else f"{sp.stem}.o"
                            op = os.path.join(out_dir, obj_name)
                            if not os.path.exists(op):
                                missing_obj = obj_name
                                break
                            obj_paths.append(op)
                        if missing_obj is not None:
                            batch_results[tc.test_id] = (False, -1, b"", f"missing batch object {missing_obj}")
                            continue
                        bin_path = os.path.join(out_dir, f"bin_{idx}")
                        run_dir = os.path.join(out_dir, f"run_{idx}")
                        os.makedirs(run_dir, exist_ok=True)
                        link_cmd = ["gcc"] + obj_paths + (["-pthread"] if has_pthread else []) + ["-lm", "-o", bin_path]
                        lr = run_proc(link_cmd, timeout=compile_timeout)
                        if lr.timed_out or lr.returncode != 0:
                            batch_results[tc.test_id] = (
                                False,
                                -1,
                                b"",
                                f"host link fail: {first_err_line(lr.stderr)}",
                            )
                            continue
                        rr = run_proc([bin_path], timeout=exec_timeout, cwd=run_dir)
                        if rr.timed_out:
                            batch_results[tc.test_id] = (False, -9, b"", "batch exec timeout")
                        else:
                            batch_results[tc.test_id] = (True, rr.returncode, rr.stdout, "")

        # Phase B (VRAM-safe: single resident daemon for daemon, GPUCC_NO_PCH=1, GPUCC_ENABLE_LEAN=1,
        # which gpucc-client forwards via GPUCC_DAEMON_ENV_KEYS, then stop daemon cleanly before cold mode!)
        daemon_mode_results: Dict[str, Dict[str, Tuple[bool, int, bytes, str]]] = {
            "daemon": {},
            "no_pch": {},
            "lean": {},
        }
        try:
            with tempfile.TemporaryDirectory(prefix="gpucc_phase1_equiv_daemon_") as dtd:
                warm_c = os.path.join(dtd, "warm.c")
                with open(warm_c, "w", encoding="utf-8") as wf:
                    wf.write("int main(void) { return 0; }\n")
                warm_env = build_compiler_env("gpucc-client", 25000, daemon_sock=equiv_sock)
                run_gpu_oom_safe(
                    [client_bin, "--daemon-sock", equiv_sock, "--timeout-ms", "25000", "-E", warm_c],
                    timeout_s=30.0,
                    env=warm_env,
                )
                daemon_modes = [
                    ("daemon", None),
                    ("no_pch", {"GPUCC_NO_PCH": "1"}),
                    ("lean", {"GPUCC_ENABLE_LEAN": "1"}),
                ]
                for mname, menv in daemon_modes:
                    for idx, tc in enumerate(exec_cases):
                        d_bin = os.path.join(dtd, f"{mname}_{idx}.out")
                        d_run = os.path.join(dtd, f"run_{mname}_{idx}")
                        os.makedirs(d_run, exist_ok=True)
                        all_sources = [tc.src_path] + list(tc.extra_sources)
                        tc_flags = effective_case_flags(tc, "gpucc-client", client_bin, cli_std_flag)
                        cmd = build_compile_cmd(
                            "gpucc-client", client_bin, all_sources, d_bin, tc.include_dirs,
                            verify=verify, timeout_ms=timeout_ms, daemon_sock=equiv_sock,
                            extra_flags=tc_flags,
                        )
                        env = build_compiler_env("gpucc-client", timeout_ms, daemon_sock=equiv_sock, extra_env=menv)
                        cr = run_gpu_oom_safe(cmd, timeout_s=compile_timeout, env=env)
                        if cr.timed_out or cr.returncode == 124:
                            daemon_mode_results[mname][tc.test_id] = (False, -9, b"", f"{mname} compile timeout")
                            continue
                        if cr.returncode != 0:
                            daemon_mode_results[mname][tc.test_id] = (
                                False, -1, b"", f"{mname} compile fail: {first_err_line(cr.stderr)}"
                            )
                            continue
                        rr = run_proc([d_bin], timeout=exec_timeout, cwd=d_run)
                        if rr.timed_out:
                            daemon_mode_results[mname][tc.test_id] = (False, -9, b"", f"{mname} exec timeout")
                        else:
                            daemon_mode_results[mname][tc.test_id] = (True, rr.returncode, rr.stdout, "")
        finally:
            try:
                run_proc([client_bin, "--daemon-stop", "--daemon-sock", equiv_sock], timeout=5.0)
            except Exception:
                pass
            if os.path.exists(equiv_sock):
                try:
                    os.unlink(equiv_sock)
                except OSError:
                    pass

        # Phase C (VRAM-safe: serialize cold standalone gpucc compiles while gcc-ref & runs parallelize)
        gpu_sem = threading.Semaphore(1)

        def check_gpucc_equiv(tc: TestCase) -> TestResult:
            ts = time.monotonic()
            with tempfile.TemporaryDirectory(prefix="gpucc_phase1_eq_") as td:
                ok_ref, ref_rc, ref_out, ref_err = run_gcc_reference(
                    tc, td, compile_timeout, exec_timeout, cli_std_flag=cli_std_flag
                )
                if not ok_ref:
                    return TestResult(tc.test_id, tc.suite, "FAIL", "REF_FAIL", ref_err, time.monotonic() - ts)

                m_bin = os.path.join(td, "cold.out")
                m_run = os.path.join(td, "run_cold")
                os.makedirs(m_run, exist_ok=True)
                all_sources = [tc.src_path] + list(tc.extra_sources)
                tc_flags = effective_case_flags(tc, "gpucc", gpucc_bin, cli_std_flag)
                cmd = build_compile_cmd(
                    "gpucc",
                    gpucc_bin,
                    all_sources,
                    m_bin,
                    tc.include_dirs,
                    verify=verify,
                    timeout_ms=timeout_ms,
                    extra_flags=tc_flags,
                )
                env = build_compiler_env("gpucc", timeout_ms)
                with gpu_sem:
                    cr = run_gpu_oom_safe(cmd, timeout_s=compile_timeout, env=env)
                if cr.timed_out or cr.returncode == 124:
                    return TestResult(tc.test_id, tc.suite, "TIMEOUT", "EQUIV_COLD", "cold compile timeout", time.monotonic() - ts)
                if cr.returncode != 0:
                    return TestResult(tc.test_id, tc.suite, "FAIL", "EQUIV_COLD", f"cold compile fail: {first_err_line(cr.stderr)}", time.monotonic() - ts)
                rr = run_proc([m_bin], timeout=exec_timeout, cwd=m_run)
                if rr.timed_out:
                    return TestResult(tc.test_id, tc.suite, "TIMEOUT", "EQUIV_COLD", "cold exec timeout", time.monotonic() - ts)

                observed: Dict[str, Tuple[int, bytes]] = {"cold": (rr.returncode, rr.stdout)}

                for mname in ("daemon", "no_pch", "lean"):
                    m_ok, m_rc, m_out, m_err = daemon_mode_results[mname][tc.test_id]
                    if not m_ok:
                        return TestResult(tc.test_id, tc.suite, "FAIL", f"EQUIV_{mname.upper()}", m_err, time.monotonic() - ts)
                    observed[mname] = (m_rc, m_out)

                b_ok, b_rc, b_out, b_err = batch_results[tc.test_id]
                if not b_ok:
                    return TestResult(tc.test_id, tc.suite, "FAIL", "EQUIV_BATCH", b_err, time.monotonic() - ts)
                observed["batch_multipch"] = (b_rc, b_out)

                for mname, (mrc, mout) in observed.items():
                    if mrc != ref_rc or mout != ref_out:
                        return TestResult(
                            tc.test_id,
                            tc.suite,
                            "FAIL",
                            "EQUIV_MISMATCH",
                            f"mode '{mname}' produced (rc={mrc}, {len(mout)}B) != ref (rc={ref_rc}, {len(ref_out)}B)",
                            time.monotonic() - ts,
                        )
                return TestResult(tc.test_id, tc.suite, "PASS", "", "", time.monotonic() - ts)

        with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, min(jobs, 8))) as ex:
            results = list(ex.map(check_gpucc_equiv, exec_cases))
        return results, time.monotonic() - t0

    # GCC / Clang equivalence validation: single (-O0) vs multi-file -c batch vs -O1
    cc_flag_groups: Dict[Tuple[str, ...], List[TestCase]] = {}
    for tc in exec_cases:
        fkey = tuple(effective_case_flags(tc, compiler, compiler_bin, cli_std_flag))
        cc_flag_groups.setdefault(fkey, []).append(tc)

    batch_results = {}
    with tempfile.TemporaryDirectory(prefix="gpucc_phase1_cc_equiv_") as btd:
        chunk_size = 20
        wave_counter = 0
        for fkey, grp_cases in cc_flag_groups.items():
            grp_flags = list(fkey)
            has_pthread = "-pthread" in grp_flags or "-lpthread" in grp_flags
            has_std = any(f.startswith("-std=") for f in grp_flags)
            for start in range(0, len(grp_cases), chunk_size):
                chunk = grp_cases[start : start + chunk_size]
                out_dir = os.path.join(btd, f"wave_{wave_counter}")
                wave_counter += 1
                os.makedirs(out_dir, exist_ok=True)

                wave_srcs = []
                case_srcs: List[List[Path]] = []
                for tc in chunk:
                    srcs = [tc.src_path] + list(tc.extra_sources)
                    case_srcs.append(srcs)
                    wave_srcs.extend(srcs)

                stems = [sp.stem for sp in wave_srcs]
                can_multi = len(set(stems)) == len(stems)
                if can_multi:
                    cmd = [compiler_bin]
                    if not has_std:
                        cmd.append("-std=gnu99")
                    cmd.append("-w")
                    if not any(f.startswith("-O") for f in grp_flags):
                        cmd.append("-O0")
                    cmd.extend(grp_flags)
                    inc_seen = set()
                    for tc in chunk:
                        for inc in tc.include_dirs:
                            s_inc = str(inc)
                            if s_inc not in inc_seen:
                                inc_seen.add(s_inc)
                                cmd.append(f"-I{s_inc}")
                    cmd.append("-c")
                    for sp in wave_srcs:
                        cmd.append(str(sp))
                    br = run_proc(cmd, timeout=max(compile_timeout * 2.0, 20.0), cwd=out_dir)
                    if br.timed_out or br.returncode != 0:
                        msg = f"multi -c fail: {first_err_line(br.stderr)}"
                        for tc in chunk:
                            batch_results[tc.test_id] = (False, -1, b"", msg)
                        continue
                    for idx, tc in enumerate(chunk):
                        obj_paths = [os.path.join(out_dir, f"{sp.stem}.o") for sp in case_srcs[idx]]
                        bin_path = os.path.join(out_dir, f"bin_{idx}")
                        run_dir = os.path.join(out_dir, f"run_{idx}")
                        os.makedirs(run_dir, exist_ok=True)
                        link_cmd = [compiler_bin] + obj_paths + (["-pthread"] if has_pthread else []) + ["-lm", "-o", bin_path]
                        lr = run_proc(link_cmd, timeout=compile_timeout)
                        if lr.timed_out or lr.returncode != 0:
                            batch_results[tc.test_id] = (False, -1, b"", f"link fail: {first_err_line(lr.stderr)}")
                            continue
                        rr = run_proc([bin_path], timeout=exec_timeout, cwd=run_dir)
                        batch_results[tc.test_id] = (not rr.timed_out, rr.returncode, rr.stdout, "timeout" if rr.timed_out else "")
                else:
                    for idx, tc in enumerate(chunk):
                        obj_paths = []
                        failed_c = False
                        for sub_idx, sp in enumerate(case_srcs[idx]):
                            obj_path = os.path.join(out_dir, f"{idx:04d}_{sub_idx:02d}_{sp.stem}.o")
                            cmd = build_compile_cmd(
                                compiler, compiler_bin, sp, obj_path, tc.include_dirs,
                                compile_only=True, extra_flags=grp_flags, link_math=False,
                            )
                            br = run_proc(cmd, timeout=compile_timeout)
                            if br.timed_out or br.returncode != 0:
                                batch_results[tc.test_id] = (False, -1, b"", f"-c fail: {first_err_line(br.stderr)}")
                                failed_c = True
                                break
                            obj_paths.append(obj_path)
                        if failed_c:
                            continue
                        bin_path = os.path.join(out_dir, f"bin_{idx}")
                        run_dir = os.path.join(out_dir, f"run_{idx}")
                        os.makedirs(run_dir, exist_ok=True)
                        link_cmd = [compiler_bin] + obj_paths + (["-pthread"] if has_pthread else []) + ["-lm", "-o", bin_path]
                        lr = run_proc(link_cmd, timeout=compile_timeout)
                        if lr.timed_out or lr.returncode != 0:
                            batch_results[tc.test_id] = (False, -1, b"", f"link fail: {first_err_line(lr.stderr)}")
                            continue
                        rr = run_proc([bin_path], timeout=exec_timeout, cwd=run_dir)
                        batch_results[tc.test_id] = (not rr.timed_out, rr.returncode, rr.stdout, "timeout" if rr.timed_out else "")

    def check_cc_equiv(tc: TestCase) -> TestResult:
        ts = time.monotonic()
        all_sources = [tc.src_path] + list(tc.extra_sources)
        tc_flags = effective_case_flags(tc, compiler, compiler_bin, cli_std_flag)
        with tempfile.TemporaryDirectory(prefix="gpucc_phase1_cceq_") as td:
            # Mode 1: single -O0 (or test's effective flags)
            b1 = os.path.join(td, "single.out")
            r1d = os.path.join(td, "r1")
            os.makedirs(r1d, exist_ok=True)
            c1 = run_proc(
                build_compile_cmd(compiler, compiler_bin, all_sources, b1, tc.include_dirs, extra_flags=tc_flags),
                timeout=compile_timeout,
            )
            if c1.timed_out or c1.returncode != 0:
                return TestResult(tc.test_id, tc.suite, "FAIL", "EQUIV_SINGLE", first_err_line(c1.stderr), time.monotonic() - ts)
            r1 = run_proc([b1], timeout=exec_timeout, cwd=r1d)
            if r1.timed_out:
                return TestResult(tc.test_id, tc.suite, "TIMEOUT", "EQUIV_SINGLE", "exec timeout", time.monotonic() - ts)

            # Mode 2: multi-file -c batch + link
            b_ok, b_rc, b_out, b_err = batch_results[tc.test_id]
            if not b_ok:
                return TestResult(tc.test_id, tc.suite, "FAIL", "EQUIV_MULTI_OBJ", b_err, time.monotonic() - ts)

            # Mode 3: -O1 (keeping -fno-inline if specified)
            b3 = os.path.join(td, "opt1.out")
            r3d = os.path.join(td, "r3")
            os.makedirs(r3d, exist_ok=True)
            opt_flags = list(tc_flags)
            if not any(f.startswith("-O") for f in opt_flags):
                opt_flags.append("-O1")
            c3 = run_proc(
                build_compile_cmd(compiler, compiler_bin, all_sources, b3, tc.include_dirs, extra_flags=opt_flags),
                timeout=compile_timeout,
            )
            if c3.timed_out or c3.returncode != 0:
                return TestResult(tc.test_id, tc.suite, "FAIL", "EQUIV_O1", first_err_line(c3.stderr), time.monotonic() - ts)
            r3 = run_proc([b3], timeout=exec_timeout, cwd=r3d)
            if r3.timed_out:
                return TestResult(tc.test_id, tc.suite, "TIMEOUT", "EQUIV_O1", "exec timeout", time.monotonic() - ts)

            if not (r1.returncode == b_rc == r3.returncode == 0 and r1.stdout == b_out == r3.stdout):
                return TestResult(
                    tc.test_id,
                    tc.suite,
                    "FAIL",
                    "EQUIV_MISMATCH",
                    f"single=({r1.returncode},{len(r1.stdout)}B) batch=({b_rc},{len(b_out)}B) O1=({r3.returncode},{len(r3.stdout)}B)",
                    time.monotonic() - ts,
                )
            return TestResult(tc.test_id, tc.suite, "PASS", "", "", time.monotonic() - ts)

    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as ex:
        results = list(ex.map(check_cc_equiv, exec_cases))

    return results, time.monotonic() - t0


# ---------------------------------------------------------------------------
# Main Runner & Reporting
# ---------------------------------------------------------------------------

def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="High-throughput parallel Phase 1 conformance, preprocessor, snapshot & equivalence test runner."
    )
    parser.add_argument(
        "--compiler",
        choices=["gcc", "clang", "gpucc", "gpucc-client"],
        default="gpucc",
        help="Compiler under test (default: gpucc)",
    )
    parser.add_argument(
        "--compiler-bin",
        default=None,
        help="Override path to compiler binary",
    )
    parser.add_argument(
        "--suite",
        choices=["all", "smoke", "c11-c23", "c-testsuite", "gcc-torture", "preprocessor", "snapshots", "existing"],
        default="all",
        help="Test suite to run (default: all)",
    )
    parser.add_argument(
        "--std",
        default=None,
        help="Optional C standard flag for multi-standard runs (e.g. c99, c11, c17, c23, c2x, gnu99, gnu11, gnu17, gnu23)",
    )
    parser.add_argument(
        "--opt",
        default=None,
        help="Optional optimization flag appended to target compile commands (e.g. -O2, O2, -O3, -Os)",
    )
    parser.add_argument(
        "--opt-matrix",
        default=None,
        help="Comma-separated optimization levels (e.g. O0,O1,O2,O3,Os) to cross-verify pass/output equivalence",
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
        help="Max concurrent GPU daemons / GPU compiles for gpucc (default: 1, ~7.25 GB VRAM each)",
    )
    parser.add_argument(
        "--limit",
        type=int,
        default=None,
        help="Limit total number of tests executed (useful for quick smoke or equivalence checks)",
    )
    parser.add_argument(
        "--filter",
        default=None,
        help="Only run tests whose ID matches this substring/regex",
    )
    parser.add_argument(
        "--compile-timeout",
        type=float,
        default=15.0,
        help="Compile timeout in seconds (default: 15.0)",
    )
    parser.add_argument(
        "--exec-timeout",
        type=float,
        default=5.0,
        help="Execution timeout in seconds (default: 5.0)",
    )
    parser.add_argument(
        "--verify",
        action="store_true",
        help="Pass --verify (--verify-ir + --verify-elf) to gpucc/gpucc-client",
    )
    parser.add_argument(
        "--pp-mode",
        choices=["both", "diff", "run"],
        default="both",
        help="Mode for preprocessor suite: both (-E token diff + compile-run), diff, or run (default: both)",
    )
    parser.add_argument(
        "--xfail",
        default=None,
        help="Path to XFAIL manifest (<suite>/<rel_path> # <CATEGORY>: <reason>)",
    )
    parser.add_argument(
        "--write-xfail",
        default=None,
        help="Write all FAIL/TIMEOUT tests to this XFAIL manifest path",
    )
    parser.add_argument(
        "--check-equivalence",
        action="store_true",
        help="Run Mode-Equivalence Oracle across compiler modes instead of standard single-mode run",
    )
    parser.add_argument(
        "--json-out",
        default=None,
        help="Write structured JSON report to file",
    )
    parser.add_argument(
        "--verbose",
        "-v",
        action="store_true",
        help="Print detailed failure diagnostics",
    )

    eff_argv: List[str] = []
    raw_av = list(sys.argv[1:] if argv is None else argv)
    idx_av = 0
    while idx_av < len(raw_av):
        tok = raw_av[idx_av]
        if (
            tok in ("--opt", "--opt-matrix", "--std")
            and idx_av + 1 < len(raw_av)
            and (raw_av[idx_av + 1].startswith("-O") or raw_av[idx_av + 1].startswith("-std="))
        ):
            eff_argv.append(f"{tok}={raw_av[idx_av + 1]}")
            idx_av += 2
            continue
        eff_argv.append(tok)
        idx_av += 1

    args = parser.parse_args(eff_argv)
    compiler_bin = args.compiler_bin or DEFAULT_BINS[args.compiler]
    jobs = args.jobs if args.jobs is not None else (4 if is_gpucc(args.compiler) else 32)
    jobs = max(1, jobs)

    # Verify compiler binary exists
    if "/" in compiler_bin:
        if not os.path.isfile(compiler_bin) or not os.access(compiler_bin, os.X_OK):
            print(f"ERROR: compiler binary not found or not executable: {compiler_bin}", file=sys.stderr)
            return 2
    else:
        if shutil.which(compiler_bin) is None:
            print(f"ERROR: compiler binary not found in PATH: {compiler_bin}", file=sys.stderr)
            return 2

    cli_std_flag = normalize_std_flag(args.std)
    try:
        cli_opt_flag = normalize_opt_flag(args.opt)
        opt_matrix_levels = parse_opt_matrix_csv(args.opt_matrix)
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    cases = discover_suite(args.suite)
    if args.filter:
        fre = re.compile(args.filter)
        cases = [c for c in cases if fre.search(c.test_id)]
    if args.limit is not None:
        cases = cases[: args.limit]
    elif args.check_equivalence and args.suite == "all":
        # Default sensible subset when --check-equivalence is used with --suite all
        cases = [c for c in cases if c.suite == "c-testsuite"][:40] + [
            c for c in cases if c.suite == "c11-c23"
        ]

    if not cases:
        print(f"No tests discovered for suite '{args.suite}'.", file=sys.stderr)
        return 2

    xfails = load_xfail_manifest(args.xfail)
    t_start = time.monotonic()
    per_opt_matrix_counts: Dict[str, Dict[str, int]] = {
        fl: {"PASS": 0, "FAIL": 0, "TIMEOUT": 0} for fl in opt_matrix_levels
    }
    matrix_lock = threading.Lock()

    if args.check_equivalence:
        # If an XFAIL manifest is supplied with --check-equivalence, skip known-failing
        # baseline tests so we test mode-equivalence strictly on passing tests.
        if xfails:
            cases = [c for c in cases if c.test_id not in xfails]
        results, wall_s = run_mode_equivalence(
            cases=cases,
            compiler=args.compiler,
            compiler_bin=compiler_bin,
            jobs=jobs,
            compile_timeout=args.compile_timeout,
            exec_timeout=args.exec_timeout,
            verify=args.verify,
            verbose=args.verbose,
            cli_std_flag=cli_std_flag,
        )
    elif opt_matrix_levels:
        daemon_pool = DaemonPool(args.compiler, compiler_bin, jobs, num_daemons=args.daemons)

        def matrix_worker(tc: TestCase) -> TestResult:
            raw_status, cat, reason, dt, per_opt = execute_opt_matrix_test(
                tc=tc,
                compiler=args.compiler,
                compiler_bin=compiler_bin,
                opt_levels=opt_matrix_levels,
                compile_timeout=args.compile_timeout,
                exec_timeout=args.exec_timeout,
                verify=args.verify,
                pp_mode=args.pp_mode,
                daemon_pool=daemon_pool,
                cli_std_flag=cli_std_flag,
            )
            if per_opt:
                with matrix_lock:
                    for fl, st in per_opt.items():
                        bucket = "PASS" if st == "PASS" else ("TIMEOUT" if st == "TIMEOUT" else "FAIL")
                        per_opt_matrix_counts[fl][bucket] += 1

            in_xfail = tc.test_id in xfails
            first_opt = opt_matrix_levels[0]
            baseline_passed = per_opt.get(first_opt) == "PASS"
            if raw_status == "PASS":
                status = "XPASS" if in_xfail else "PASS"
            elif raw_status in ("FAIL", "TIMEOUT"):
                # Never mask an optimizer regression where baseline (e.g. -O0) passed!
                if in_xfail and not baseline_passed:
                    status = "XFAIL"
                else:
                    status = raw_status
            else:
                status = raw_status  # SKIP
            return TestResult(tc.test_id, tc.suite, status, cat, reason, dt)

        try:
            daemon_pool.prewarm()
            with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as ex:
                results = list(ex.map(matrix_worker, cases))
        finally:
            daemon_pool.shutdown_all()
        wall_s = time.monotonic() - t_start
    else:
        daemon_pool = DaemonPool(args.compiler, compiler_bin, jobs, num_daemons=args.daemons)

        def worker(tc: TestCase) -> TestResult:
            raw_status, cat, reason, dt = execute_single_test(
                tc=tc,
                compiler=args.compiler,
                compiler_bin=compiler_bin,
                compile_timeout=args.compile_timeout,
                exec_timeout=args.exec_timeout,
                verify=args.verify,
                pp_mode=args.pp_mode,
                daemon_pool=daemon_pool,
                cli_std_flag=cli_std_flag,
                cli_opt_flag=cli_opt_flag,
            )

            in_xfail = tc.test_id in xfails
            if raw_status == "PASS":
                status = "XPASS" if in_xfail else "PASS"
            elif raw_status in ("FAIL", "TIMEOUT"):
                status = "XFAIL" if in_xfail else raw_status
            else:
                status = raw_status  # SKIP
            return TestResult(tc.test_id, tc.suite, status, cat, reason, dt)

        try:
            daemon_pool.prewarm()
            with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as ex:
                results = list(ex.map(worker, cases))
        finally:
            daemon_pool.shutdown_all()
        wall_s = time.monotonic() - t_start

    # Aggregate counts overall, per-suite, and per failure category
    counts = {"PASS": 0, "XFAIL": 0, "FAIL": 0, "XPASS": 0, "TIMEOUT": 0, "SKIP": 0}
    per_suite: Dict[str, Dict[str, int]] = {}
    categories: Dict[str, int] = {}
    per_suite_categories: Dict[str, Dict[str, int]] = {}
    for r in results:
        counts[r.status] = counts.get(r.status, 0) + 1
        sc = per_suite.setdefault(r.suite, {"PASS": 0, "XFAIL": 0, "FAIL": 0, "XPASS": 0, "TIMEOUT": 0, "SKIP": 0})
        sc[r.status] += 1
        if r.status in ("FAIL", "TIMEOUT", "XFAIL") and r.category:
            categories[r.category] = categories.get(r.category, 0) + 1
            psc = per_suite_categories.setdefault(r.suite, {})
            psc[r.category] = psc.get(r.category, 0) + 1

    # Write XFAIL manifest if requested
    if args.write_xfail:
        x_path = Path(args.write_xfail)
        x_path.parent.mkdir(parents=True, exist_ok=True)
        failing = [r for r in results if r.status in ("FAIL", "TIMEOUT", "XFAIL")]
        with open(x_path, "w", encoding="utf-8") as xf:
            xf.write(
                f"# XFAIL manifest generated by scripts/run_tests.py\n"
                f"# Compiler: {args.compiler} ({compiler_bin}) | Suite: {args.suite} | Count: {len(failing)}\n"
                f"# Format: <suite>/<rel_path> # <CATEGORY>: <reason>\n"
            )
            for r in sorted(failing, key=lambda x: x.test_id):
                cat = r.category or r.status
                reason_clean = (r.reason or "failed").replace("\n", " ")[:140]
                xf.write(f"{r.test_id} # {cat}: {reason_clean}\n")

    # Write JSON report if requested
    if args.json_out:
        j_path = Path(args.json_out)
        j_path.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "compiler": args.compiler,
            "compiler_bin": compiler_bin,
            "suite": args.suite,
            "std": args.std,
            "opt": cli_opt_flag,
            "opt_matrix": opt_matrix_levels,
            "per_opt_counts": per_opt_matrix_counts if opt_matrix_levels else {},
            "check_equivalence": args.check_equivalence,
            "verify": args.verify,
            "jobs": jobs,
            "wall_seconds": round(wall_s, 3),
            "counts": counts,
            "per_suite": per_suite,
            "categories": categories,
            "per_suite_categories": per_suite_categories,
            "failures": [
                {
                    "test_id": r.test_id,
                    "suite": r.suite,
                    "status": r.status,
                    "category": r.category,
                    "reason": r.reason,
                    "elapsed_s": round(r.elapsed_s, 3),
                }
                for r in results
                if r.status in ("FAIL", "TIMEOUT", "XPASS")
            ],
        }
        with open(j_path, "w", encoding="utf-8") as jf:
            json.dump(payload, jf, indent=2)

    # Human-readable summary
    mode_tag = " [EQUIVALENCE]" if args.check_equivalence else ""
    if opt_matrix_levels:
        mode_tag += f" [OPT-MATRIX: {','.join(opt_matrix_levels)}]"
    elif cli_opt_flag:
        mode_tag += f" [OPT: {cli_opt_flag}]"
    print(f"=== gpucc Phase 1 Test Runner ({args.compiler}, suite={args.suite}{mode_tag}, jobs={jobs}) ===")
    for sname, sc in per_suite.items():
        total_s = sum(sc.values())
        print(
            f"  {sname:<14} total={total_s:<4} "
            f"PASS={sc['PASS']:<4} XFAIL={sc['XFAIL']:<4} FAIL={sc['FAIL']:<4} "
            f"XPASS={sc['XPASS']:<3} TIMEOUT={sc['TIMEOUT']:<3} SKIP={sc['SKIP']}"
        )
    if opt_matrix_levels:
        opt_summary_parts = [
            f"{fl}:PASS={per_opt_matrix_counts[fl]['PASS']},FAIL={per_opt_matrix_counts[fl]['FAIL'] + per_opt_matrix_counts[fl]['TIMEOUT']}"
            for fl in opt_matrix_levels
        ]
        print(f"OPT-MATRIX: {' | '.join(opt_summary_parts)}")
    print(
        f"TOTAL: {len(results)} tests in {wall_s:.2f}s | "
        f"PASS={counts['PASS']} XFAIL={counts['XFAIL']} FAIL={counts['FAIL']} "
        f"XPASS={counts['XPASS']} TIMEOUT={counts['TIMEOUT']} SKIP={counts['SKIP']}"
    )
    if categories:
        cat_str = " ".join(f"{k}={v}" for k, v in sorted(categories.items(), key=lambda kv: (-kv[1], kv[0])))
        print(f"CATEGORIES: {cat_str}")

    # Show unexpected failures / timeouts / XPASS
    bad = [r for r in results if r.status in ("FAIL", "TIMEOUT")]
    if bad:
        show_n = len(bad) if args.verbose else min(len(bad), 25)
        print(f"\nUnexpected failures/timeouts (showing {show_n}/{len(bad)}):")
        for r in bad[:show_n]:
            print(f"  [{r.status}] {r.test_id} ({r.category}): {r.reason}")

    xpasses = [r for r in results if r.status == "XPASS"]
    if xpasses:
        show_n = len(xpasses) if args.verbose else min(len(xpasses), 20)
        print(f"\nNewly passing XFAIL tests (XPASS, showing {show_n}/{len(xpasses)}):")
        for r in xpasses[:show_n]:
            print(f"  [XPASS] {r.test_id}")

    return 0 if (counts["FAIL"] == 0 and counts["TIMEOUT"] == 0) else 1


if __name__ == "__main__":
    sys.exit(main())
