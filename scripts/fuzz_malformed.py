#!/usr/bin/env python3
"""
Adversarial Malformed-Input Mutation Fuzzer for gpucc (Phase 3).

Targets gpucc's parallel GPU compiler stages:
  - 9-state DFA monoid lexer across 4KB chunks
  - CUB radix-sort brace indexer (struct_index.cu)
  - Parallel parenthesis matcher (launch_match_func_parens)
  - Recursive/work-stealing GPU parser & codegen
  - Resident VRAM daemon (gpucc-client survival canary probe)

Supports gcc, clang, gpucc, and gpucc-client, single-TU and --batch-wave K modes.
"""

import argparse
import concurrent.futures
import json
import os
import random
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from collections import defaultdict
from pathlib import Path
from typing import Callable, Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent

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


# ---------------------------------------------------------------------------
# 10 Targeted GPU-Stressing Mutation Strategies
# ---------------------------------------------------------------------------

def _mut_unmatched_braces(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Stress struct_index.cu d_match[] == UINT32_MAX with unmatched { or }."""
    text = src.decode("latin1")
    mode = rng.choice(["drop_rbrace", "drop_lbrace", "inject_lbraces", "inject_rbraces", "swap_braces"])
    if mode == "drop_rbrace" and "}" in text:
        idxs = [i for i, ch in enumerate(text) if ch == "}"]
        pos = rng.choice(idxs)
        text = text[:pos] + text[pos + 1:]
    elif mode == "drop_lbrace" and "{" in text:
        idxs = [i for i, ch in enumerate(text) if ch == "{"]
        pos = rng.choice(idxs)
        text = text[:pos] + text[pos + 1:]
    elif mode == "inject_lbraces":
        pos = rng.randint(0, len(text))
        count = rng.randint(1, 16)
        text = text[:pos] + ("{" * count) + text[pos:]
    elif mode == "inject_rbraces":
        pos = rng.randint(0, len(text))
        count = rng.randint(1, 16)
        text = text[:pos] + ("}" * count) + text[pos:]
    else:
        pos = rng.randint(0, len(text))
        text = text[:pos] + " } { } { " + text[pos:]
    return text.encode("latin1")


def _mut_unmatched_parens(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Stress launch_match_func_parens with unbalanced ( or )."""
    text = src.decode("latin1")
    mode = rng.choice(["drop_rparen", "drop_lparen", "inject_lparens", "inject_rparens", "nested_broken"])
    if mode == "drop_rparen" and ")" in text:
        idxs = [i for i, ch in enumerate(text) if ch == ")"]
        pos = rng.choice(idxs)
        text = text[:pos] + text[pos + 1:]
    elif mode == "drop_lparen" and "(" in text:
        idxs = [i for i, ch in enumerate(text) if ch == "("]
        pos = rng.choice(idxs)
        text = text[:pos] + text[pos + 1:]
    elif mode == "inject_lparens":
        pos = rng.randint(0, len(text))
        text = text[:pos] + ("(" * rng.randint(1, 12)) + text[pos:]
    elif mode == "inject_rparens":
        pos = rng.randint(0, len(text))
        text = text[:pos] + (")" * rng.randint(1, 12)) + text[pos:]
    else:
        text += "\nint broken_call(int a, int b { return (a + (b * 2); }\n"
    return text.encode("latin1")


def _mut_random_truncation(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Cut file mid-identifier, mid-string, mid-block-comment, or mid-function."""
    variant = rng.choice(["mid_file", "mid_string", "mid_comment", "mid_ident", "mid_func"])
    if variant == "mid_file" and len(src) > 4:
        cut = rng.randint(1, max(1, len(src) - 1))
        return src[:cut]
    elif variant == "mid_string":
        return src + b'\nconst char *trunc_s = "unterminated_string_payload_' + (b"x" * rng.randint(1, 64))
    elif variant == "mid_comment":
        return src + b"\n/* unterminated block comment " + (b"* " * rng.randint(1, 32))
    elif variant == "mid_ident":
        return b"int long_truncated_identifier_name_" + (b"z" * rng.randint(5, 40))
    else:
        return b"int f(int a, int b) {\n    int s = a + b;\n    if (s > 0) {\n        return s +"


def _mut_cross_chunk_unterminated_literal(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Insert >8KB payload crossing 4KB GPU lexer chunks followed by unclosed \", ', or /*."""
    # Build >8KB valid padding crossing at least two 4096-byte lexer chunks
    n_lines = rng.randint(220, 340)  # ~9KB to ~14KB
    pad_lines = [f"static int pad_var_{i} = {i};\n" for i in range(n_lines)]
    prefix = "".join(pad_lines)
    delim = rng.choice(['"', "'", "/*"])
    tail_pad = "int after_chunk = 1;\n" * rng.randint(10, 220)
    if delim == '"':
        payload = f'{prefix}const char *s = "unclosed_cross_chunk_string_{rng.randint(0, 9999)}\n{tail_pad}'
    elif delim == "'":
        payload = f"{prefix}int ch = 'unclosed_cross_chunk_char\n{tail_pad}"
    else:
        payload = f"{prefix}/* unclosed cross-chunk block comment\n{tail_pad}"
    return payload.encode("latin1")


def _mut_deep_brace_nesting(src: bytes, rng: random.Random, filename: str) -> bytes:
    """256-1024 nested '{' blocks to stress GPU thread stack (49152B) & depth arrays."""
    depth = rng.randint(256, 1024)
    matched = rng.choice([True, False])
    openers = "{\n" * depth
    if matched:
        closers = "}\n" * depth
    else:
        # Leave unmatched braces on purpose
        closers = "}\n" * rng.randint(0, depth // 2)
    body = f"int deep_braces(int x) {{\n{openers}x += 1;\n{closers}return x;\n}}\n"
    return body.encode("latin1")


def _mut_deep_expr_nesting(src: bytes, rng: random.Random, filename: str) -> bytes:
    """256-1024 nested '(' expressions to stress recursive parser stack."""
    depth = rng.randint(256, 1024)
    style = rng.choice(["parens", "unclosed_parens", "unary_chain"])
    if style == "parens":
        expr = ("(" * depth) + "x" + (")" * depth)
    elif style == "unclosed_parens":
        expr = ("(" * depth) + "x" + (")" * (depth - rng.randint(1, 32)))
    else:
        expr = ("-(" * depth) + "x" + (")" * depth)
    code = f"int deep_expr(int x) {{\n    return {expr};\n}}\n"
    return code.encode("latin1")


def _mut_corrupt_preprocessor(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Self-recursive macros, #if 1/0, unclosed #if, self-#include, 50-arg malformed macro."""
    variant = rng.choice([
        "self_recursive_macro",
        "div_by_zero_if",
        "unclosed_if",
        "self_include_cycle",
        "macro_50_args_malformed",
        "bad_paste_and_hash",
    ])
    if variant == "self_recursive_macro":
        code = (
            "#define A B\n"
            "#define B A\n"
            "#define REC(x) REC(x + 1)\n"
            "int f(void) { return A + REC(1); }\n"
        )
    elif variant == "div_by_zero_if":
        code = "#if 1 / 0\nint x = 1;\n#endif\n"
    elif variant == "unclosed_if":
        depth = rng.randint(2, 16)
        code = ("#if 1\n" * depth) + "int x = 1;\n" + ("#endif\n" * (depth - 1))
    elif variant == "self_include_cycle":
        code = f'#include "{filename}"\nint x = 0;\n'
    elif variant == "macro_50_args_malformed":
        params = ", ".join(f"p{i}" for i in range(50))
        expr = " + ".join(f"(p{i})" for i in range(50))
        # Malformed call: wrong arg count or unterminated
        bad_args = ", ".join(str(i) for i in range(rng.choice([3, 49, 55])))
        close = "" if rng.random() < 0.4 else ")"
        code = (
            f"#define M50({params}) ({expr})\n"
            f"int f(void) {{ return M50({bad_args}{close}; }}\n"
        )
    else:
        code = "#define BAD(a, b) ## a # 123 b ##\nint x = BAD(1);\n"
    return code.encode("latin1")


def _mut_token_flood(src: bytes, rng: random.Random, filename: str) -> bytes:
    """16KB single identifier, 8000 consecutive tokens, or huge designated initializer."""
    variant = rng.choice(["ident_16k", "tokens_8k", "huge_designated_init"])
    if variant == "ident_16k":
        ident = "id_" + ("a" * 16384)
        code = f"int {ident} = 1;\nint f(void) {{ return {ident} + ; }}\n"
    elif variant == "tokens_8k":
        toks = ["+", "-", "*", "/", ";", ","]
        flood = " ".join(toks[i % len(toks)] for i in range(8000))
        code = f"int f(void) {{\n    int x = {flood}\n    return x;\n}}\n"
    else:
        code = "int arr[4] = { [1000000] = 1, [-5] = 2 };\n"
    return code.encode("latin1")


def _mut_random_token_deletion_and_shuffle(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Delete random semicolons/keywords/identifiers and shuffle adjacent tokens."""
    text = src.decode("latin1")
    tokens = re.findall(r"[A-Za-z_]\w*|\d+|[^\sA-Za-z0-9_]", text)
    if len(tokens) < 4:
        tokens = ["int", "f", "(", "int", "x", ")", "{", "int", "y", "=", "x", "+", "1", ";", "return", "y", ";", "}"]
    # Delete 15%-40% of tokens
    kept = []
    for tok in tokens:
        if rng.random() < 0.25:
            continue
        kept.append(tok)
    if not kept:
        kept = ["int", ";", "}"]
    # Perform several adjacent/random swaps
    for _ in range(min(8, max(1, len(kept) // 3))):
        i = rng.randrange(len(kept))
        j = rng.randrange(len(kept))
        kept[i], kept[j] = kept[j], kept[i]
    return (" ".join(kept) + "\n").encode("latin1")


def _mut_binary_and_nul_injection(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Inject NUL (0x00), high bytes (0x80..0xFF), and CR (0x0D) into source."""
    buf = bytearray(src if len(src) > 0 else b"int f(void) { return 0; }\n")
    n_inject = rng.randint(4, 32)
    for _ in range(n_inject):
        pos = rng.randint(0, len(buf))
        choice = rng.choice(["nul", "high", "cr", "ctrl"])
        if choice == "nul":
            chunk = b"\x00" * rng.randint(1, 4)
        elif choice == "high":
            chunk = bytes(rng.randint(0x80, 0xFF) for _ in range(rng.randint(1, 6)))
        elif choice == "cr":
            chunk = b"\r" * rng.randint(1, 3)
        else:
            chunk = bytes([rng.choice([0x01, 0x07, 0x0B, 0x0C, 0x1B, 0x7F])])
        buf[pos:pos] = chunk
    return bytes(buf)


def _mut_c11_malformed_generic(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Malformed C11 _Generic(...) associations: unbalanced types/colons, empty expr, nested broken _Generic."""
    variant = rng.choice([
        "empty_controlling_expr",
        "unbalanced_colons",
        "nested_broken_generic",
        "duplicate_and_invalid_types",
        "unterminated_generic",
    ])
    if variant == "empty_controlling_expr":
        code = "int f(void) { return _Generic(, int: 1, default: 2); }\n"
    elif variant == "unbalanced_colons":
        code = (
            "int f(int x) {\n"
            "    return _Generic((x), int: , : 10, double 20, default: : 30, char*: );\n"
            "}\n"
        )
    elif variant == "nested_broken_generic":
        depth = rng.randint(3, 12)
        inner = "_Generic(x, int: : , default)"
        for _ in range(depth):
            inner = f"_Generic((x), int: {inner}, double: "
        code = f"int f(int x) {{ return {inner}; }}\n"
    elif variant == "duplicate_and_invalid_types":
        code = (
            "struct Incomplete;\n"
            "int f(int x) {\n"
            "    return _Generic(x, int: 1, signed int: 2, void: 3, int[]: 4, "
            "struct Incomplete: 5, int(void): 6, default: 7, default: 8);\n"
            "}\n"
        )
    else:
        code = "int g = _Generic(1 + 2, int: 42, long: (1 + "
    return code.encode("latin1")


def _mut_c11_malformed_specifiers(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Malformed _Static_assert / static_assert / _Atomic / _Alignas / typeof_unqual."""
    variant = rng.choice([
        "bad_static_assert",
        "bad_atomic_spec",
        "bad_alignas",
        "bad_typeof_unqual",
        "combined_broken_c11",
    ])
    if variant == "bad_static_assert":
        code = rng.choice([
            "_Static_assert();\nint x;\n",
            "static_assert(, \"msg\");\n",
            "_Static_assert(1, 12345, \"extra\");\n",
            "int f(int n) { _Static_assert(n > 0, \"non-ice\"); return n; }\n",
            "static_assert(1 == 1, \"unclosed_assert\n",
        ])
    elif variant == "bad_atomic_spec":
        code = rng.choice([
            "_Atomic() g_a;\n",
            "_Atomic(void) g_v;\n",
            "_Atomic(int[4]) g_arr;\n",
            "_Atomic(int(int)) g_fn;\n",
            "struct S { _Atomic(int) bf : 3; };\n",
            "_Atomic(int g_unclosed = 1;\n",
        ])
    elif variant == "bad_alignas":
        code = rng.choice([
            "_Alignas() int a;\n",
            "_Alignas(3) int b;\n",
            "_Alignas(-16) int c;\n",
            "alignas(\"bad\") int d;\n",
            "typedef _Alignas(16) int bad_td;\n",
            "_Alignas(16 int unclosed;\n",
        ])
    elif variant == "bad_typeof_unqual":
        code = rng.choice([
            "typeof_unqual() x;\n",
            "typeof(1, 2, 3) y;\n",
            "struct B { unsigned bf : 4; }; int f(struct B b) { typeof_unqual(b.bf) z = 0; return z; }\n",
            "typeof_unqual(const volatile _Atomic(int) u = 1;\n",
        ])
    else:
        code = (
            "_Alignas(7) _Atomic(void) bad1;\n"
            "_Static_assert(sizeof(typeof_unqual()) == 0);\n"
        )
    return code.encode("latin1")


def _mut_c23_malformed_enum_constexpr(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Malformed C23 fixed-underlying-type enums `enum E : <broken>` and `constexpr`."""
    variant = rng.choice([
        "enum_missing_underlying",
        "enum_non_integer_underlying",
        "enum_overflow_and_redecl",
        "constexpr_uninit_or_qual",
        "constexpr_non_const_init",
    ])
    if variant == "enum_missing_underlying":
        code = "enum E : { A = 0, B = 1 };\nint f(void) { return A; }\n"
    elif variant == "enum_non_integer_underlying":
        bad_ty = rng.choice(["float", "double", "void *", "struct S", "int[4]", "_Atomic(int)"])
        code = f"struct S {{ int x; }};\nenum E : {bad_ty} {{ E0 = 0 }};\n"
    elif variant == "enum_overflow_and_redecl":
        code = (
            "enum E8 : unsigned char { OK = 1, TOO_BIG = 999, NEG = -5 };\n"
            "enum Mismatch : short;\n"
            "enum Mismatch : long long { M0 = 0 };\n"
        )
    elif variant == "constexpr_uninit_or_qual":
        code = rng.choice([
            "constexpr int uninit_cx;\n",
            "constexpr volatile int v_cx = 1;\n",
            "constexpr _Atomic int a_cx = 2;\n",
            "constexpr int fn_cx(int x) { return x + 1; }\n",
            "void f(constexpr int param_cx) {}\n",
        ])
    else:
        code = (
            "int runtime_val(void);\n"
            "int f(int x) {\n"
            "    constexpr int bad1 = x;\n"
            "    constexpr int bad2 = runtime_val();\n"
            "    return bad1 + bad2;\n"
            "}\n"
        )
    return code.encode("latin1")


def _mut_c23_malformed_preprocessor(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Malformed C23 #elifdef / #elifndef / #warning / __VA_OPT__(...) preprocessor constructs."""
    variant = rng.choice([
        "orphan_elifdef",
        "bad_elifdef_tokens",
        "malformed_warning",
        "unterminated_va_opt",
        "hash_paste_around_va_opt",
        "va_opt_in_non_variadic",
    ])
    if variant == "orphan_elifdef":
        code = rng.choice([
            "#elifdef FOO\nint x = 1;\n#endif\n",
            "#elifndef BAR\nint x = 2;\n#endif\n",
            "#ifdef FOO\nint x = 1;\n#else\nint x = 2;\n#elifdef BAR\nint x = 3;\n#endif\n",
        ])
    elif variant == "bad_elifdef_tokens":
        code = rng.choice([
            "#if 0\n#elifdef\n#endif\n",
            "#if 0\n#elifndef 12345\n#endif\n",
            "#if 0\n#elifdef A + B\n#endif\n",
        ])
    elif variant == "malformed_warning":
        code = '#warning "unterminated warning literal\n#if 1\n#warning\n'
    elif variant == "unterminated_va_opt":
        code = (
            "#define LOG(fmt, ...) printf(fmt __VA_OPT__(, __VA_ARGS__)\n"
            "int f(void) { LOG(\"hi\", 1, 2); return 0; }\n"
        )
    elif variant == "hash_paste_around_va_opt":
        code = (
            "#define BAD_PASTE(a, ...) ## __VA_OPT__(a ##) # __VA_OPT__(1) ##\n"
            "#define NEST_VA(...) __VA_OPT__(1 + __VA_OPT__(2))\n"
            "int x = BAD_PASTE(1, 2) + NEST_VA(3);\n"
        )
    else:
        code = "#define NON_VAR(a, b) (a __VA_OPT__(+ b))\nint x = NON_VAR(1, 2);\n"
    return code.encode("latin1")


def _mut_c23_malformed_digit_separators(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Malformed C23 `'` digit separators including exact 32B/64B/4KB GPU DFA chunk boundary straddles."""
    bad_lit = rng.choice([
        "1''2",
        "0x'1",
        "0X'FF",
        "0b'",
        "0b'1",
        "0b10'",
        "123'",
        "1.'2",
        "1'.5",
        "1e'2",
        "1e+'2",
        "0x1.0p'3",
    ])
    mode = rng.choice(["direct", "boundary_31_32", "boundary_63_64", "boundary_4095_4096"])
    if mode == "direct":
        code = f"int f(void) {{ int a = {bad_lit}; return a; }}\n"
        return code.encode("latin1")

    target_off = rng.choice([31, 32]) if mode == "boundary_31_32" else (
        rng.choice([63, 64]) if mode == "boundary_63_64" else rng.choice([4095, 4096])
    )
    prefix = "int g_sep = "
    if len(prefix) < target_off:
        pad_len = target_off - len(prefix)
        prefix = ("/" + "*" + ("x" * max(0, pad_len - 4)) + "*/") if pad_len >= 4 else (" " * pad_len) + prefix
        prefix = prefix[:target_off]
        # Ensure valid declaration prefix ending right at target_off
        decl = "int x="
        if target_off >= len(decl):
            spaces = " " * (target_off - len(decl))
            prefix = spaces + decl
    # Place the apostrophe of the malformed digit separator directly across target_off!
    straddle_lit = rng.choice(["1''2", "0x'1", "0b'1", "123'"])
    quote_idx = straddle_lit.index("'")
    adj_spaces = max(0, target_off - len("int x=") - quote_idx)
    exact_code = (" " * adj_spaces) + "int x=" + straddle_lit + ";\n"
    return exact_code.encode("latin1")


def _mut_c11_c23_malformed_unicode(src: bytes, rng: random.Random, filename: str) -> bytes:
    """Truncated/invalid C11 & C23 Unicode literals (u8, u, U, short/surrogate/out-of-range UCNs)."""
    variant = rng.choice([
        "truncated_u8_str",
        "short_ucn",
        "out_of_range_ucn",
        "surrogate_ucn",
        "conflicting_concat_and_multi_u8_char",
    ])
    if variant == "truncated_u8_str":
        return rng.choice([b'const char *s = u8"', b'const void *s = u"abc', b'const void *s = U"xyz'])
    elif variant == "short_ucn":
        return b"int c1 = u'\\u12';\nint c2 = U'\\U000123';\nconst char *s = u8\"\\u1\";\n"
    elif variant == "out_of_range_ucn":
        return b"unsigned int c = U'\\U00110000';\nconst char *s = u8\"\\U00FFFFFF\";\n"
    elif variant == "surrogate_ucn":
        return b"int s1 = u'\\uD800';\nint s2 = U'\\U0000DFFF';\nconst char *s3 = u8\"\\uDEAD\";\n"
    else:
        return (
            b'const void *bad_cat = u"utf16" U"utf32";\n'
            b"unsigned char bad_u8c = u8'\\u0100';\n"
            b"unsigned char multi_u8c = u8'ab';\n"
        )


STRATEGIES: Dict[str, Callable[[bytes, random.Random, str], bytes]] = {
    "unmatched_braces": _mut_unmatched_braces,
    "unmatched_parens": _mut_unmatched_parens,
    "random_truncation": _mut_random_truncation,
    "cross_chunk_unterminated_literal": _mut_cross_chunk_unterminated_literal,
    "deep_brace_nesting": _mut_deep_brace_nesting,
    "deep_expr_nesting": _mut_deep_expr_nesting,
    "corrupt_preprocessor": _mut_corrupt_preprocessor,
    "token_flood": _mut_token_flood,
    "random_token_deletion_and_shuffle": _mut_random_token_deletion_and_shuffle,
    "binary_and_nul_injection": _mut_binary_and_nul_injection,
    "c11_malformed_generic": _mut_c11_malformed_generic,
    "c11_malformed_specifiers": _mut_c11_malformed_specifiers,
    "c23_malformed_enum_constexpr": _mut_c23_malformed_enum_constexpr,
    "c23_malformed_preprocessor": _mut_c23_malformed_preprocessor,
    "c23_malformed_digit_separators": _mut_c23_malformed_digit_separators,
    "c11_c23_malformed_unicode": _mut_c11_c23_malformed_unicode,
}


# ---------------------------------------------------------------------------
# Process execution, classification, and daemon probe
# ---------------------------------------------------------------------------

def run_with_timeout(
    cmd: List[str],
    timeout_sec: float,
    env: Optional[Dict[str, str]] = None,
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


def classify_outcome(rc: int, stdout: str, stderr: str, timed_out: bool) -> Tuple[str, str]:
    combined = (stderr + "\n" + stdout).strip()
    if timed_out or rc == 124:
        return "TIMEOUT_DEADLOCK", "timed out (exit 124)"
    if rc < 0:
        sig_num = -rc
        try:
            sig_name = signal.Signals(sig_num).name
        except ValueError:
            sig_name = f"SIG{sig_num}"
        return "COMPILER_CRASH", f"killed by signal {sig_name} ({rc})"
    if rc in CRASH_EXIT_CODES:
        return "COMPILER_CRASH", f"crash exit code {rc}"
    for marker in CRASH_MARKERS:
        if marker in combined:
            return "COMPILER_CRASH", f"crash marker: {marker}"
    if rc != 0 and "[GPUCC_VERIFY_FAIL]" in combined:
        return "VERIFY_REJECT", "rejected by --verify"
    if rc != 0:
        return "CLEAN_REJECT", f"clean non-zero exit ({rc})"
    return "SILENT_ACCEPT", "compiler exited 0 on malformed input"


def stop_wedged_daemon(compiler_bin: str, daemon_sock: str) -> None:
    """Attempt graceful --daemon-stop, then kill any wedged daemon bound to daemon_sock."""
    env = os.environ.copy()
    env["GPUCC_DAEMON_SOCK"] = daemon_sock
    try:
        run_with_timeout(
            [compiler_bin, "--daemon-stop", "--daemon-sock", daemon_sock],
            timeout_sec=3.0,
            env=env,
        )
    except Exception:
        pass
    # Fallback: terminate any lingering gpucc --daemon using this exact socket path
    try:
        subprocess.run(
            ["pkill", "-9", "-f", f"--daemon-sock {daemon_sock}"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=2.0,
        )
    except Exception:
        pass
    try:
        Path(daemon_sock).unlink(missing_ok=True)
    except Exception:
        pass


def run_daemon_survival_probe(
    compiler_bin: str,
    daemon_sock: str,
    work_dir: Path,
    timeout_sec: float,
    probe_id: int,
) -> Dict[str, object]:
    """Compile and execute `int main(void) { return 42; }` via gpucc-client on daemon_sock."""
    canary_c = work_dir / f"canary_{probe_id:04d}.c"
    canary_bin = work_dir / f"canary_{probe_id:04d}.out"
    canary_c.write_text("int main(void) { return 42; }\n", encoding="utf-8")

    env = os.environ.copy()
    env["GPUCC_DAEMON_SOCK"] = daemon_sock
    cmd = [
        compiler_bin,
        "--daemon-sock",
        daemon_sock,
        str(canary_c),
        "-o",
        str(canary_bin),
    ]
    c_rc, c_out, c_err, c_to, c_elapsed = run_with_timeout(cmd, timeout_sec, env=env)
    if c_to or c_rc != 0 or not canary_bin.exists():
        return {
            "probe_id": probe_id,
            "passed": False,
            "stage": "compile",
            "compile_rc": c_rc,
            "compile_timed_out": c_to,
            "run_rc": None,
            "duration_sec": round(c_elapsed, 4),
            "stderr": (c_err + "\n" + c_out).strip()[:500],
        }

    r_rc, r_out, r_err, r_to, r_elapsed = run_with_timeout([str(canary_bin)], timeout_sec)
    passed = (not r_to) and (r_rc == 42)
    return {
        "probe_id": probe_id,
        "passed": passed,
        "stage": "run" if not passed else "ok",
        "compile_rc": c_rc,
        "compile_timed_out": False,
        "run_rc": r_rc,
        "run_timed_out": r_to,
        "duration_sec": round(c_elapsed + r_elapsed, 4),
        "stderr": (r_err + "\n" + r_out).strip()[:500] if not passed else "",
    }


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


_GCC_LT14_CACHE: Dict[str, bool] = {}


def _is_gcc_lt_14(gcc_bin: str) -> bool:
    if gcc_bin in _GCC_LT14_CACHE:
        return _GCC_LT14_CACHE[gcc_bin]
    lt14 = False
    rc, out, _, _, _ = run_with_timeout([gcc_bin, "-dumpfullversion"], timeout_sec=5.0)
    if rc == 0:
        m = re.match(r"^(\d+)", out.strip())
        if m:
            lt14 = int(m.group(1)) < 14
    else:
        prc, _, _, _, _ = run_with_timeout([gcc_bin, "-std=c23", "-x", "c", "-E", "/dev/null"], timeout_sec=5.0)
        lt14 = prc != 0
    _GCC_LT14_CACHE[gcc_bin] = lt14
    return lt14


AUTO_STD_CYCLE = ("c99", "c11", "c17", "c23")


def pick_unit_std_flags(
    std_mode: str, unit_idx: int, compiler: str, compiler_bin: str
) -> List[str]:
    """Select -std=* (and varied -pedantic-errors) for a fuzz unit."""
    if std_mode == "auto":
        chosen = AUTO_STD_CYCLE[unit_idx % len(AUTO_STD_CYCLE)]
        use_pedantic = (unit_idx % 5) != 4
    else:
        chosen = std_mode[5:] if std_mode.startswith("-std=") else std_mode
        use_pedantic = True

    if compiler == "gcc" and _is_gcc_lt_14(compiler_bin):
        if chosen == "c23":
            std_flag = "-std=c2x"
        elif chosen == "gnu23":
            std_flag = "-std=gnu2x"
        else:
            std_flag = f"-std={chosen}"
    else:
        std_flag = f"-std={chosen}"

    flags = [std_flag]
    if use_pedantic:
        flags.append("-pedantic-errors")
    return flags


def build_compile_cmd(
    compiler: str,
    compiler_bin: str,
    src_files: List[Path],
    work_dir: Path,
    item_tag: str,
    daemon_sock: Optional[str],
    timeout_sec: float = 5.0,
    std_flags: Optional[List[str]] = None,
) -> Tuple[List[str], Dict[str, str]]:
    env = os.environ.copy()
    env["LC_ALL"] = "C"
    eff_std_flags = list(std_flags) if std_flags else ["-std=c99", "-pedantic-errors"]

    if compiler == "gcc":
        cmd = [
            compiler_bin,
            *eff_std_flags,
            "-fsyntax-only",
            "-fmax-errors=10",
        ] + [str(p) for p in src_files]
    elif compiler == "clang":
        cmd = [
            compiler_bin,
            *eff_std_flags,
            "-fsyntax-only",
            "-ferror-limit=10",
        ] + [str(p) for p in src_files]
    elif compiler in ("gpucc", "gpucc-client"):
        if len(src_files) == 1:
            obj_path = work_dir / f"{item_tag}.o"
            cmd = [compiler_bin, *eff_std_flags, "-c", "-o", str(obj_path), "--verify"]
        else:
            wave_out = work_dir / f"wave_objs_{item_tag}"
            wave_out.mkdir(parents=True, exist_ok=True)
            cmd = [compiler_bin, *eff_std_flags, "-c", "--outdir", str(wave_out), "--verify"]
        if compiler == "gpucc":
            env.pop("GPUCC_DAEMON", None)
        else:
            cmd.extend(["--timeout-ms", str(max(1000, int(timeout_sec * 1000)))])
            if daemon_sock:
                cmd.extend(["--daemon-sock", daemon_sock])
                env["GPUCC_DAEMON_SOCK"] = daemon_sock
        cmd.extend(str(p) for p in src_files)
    else:
        raise ValueError(f"Unsupported compiler: {compiler}")

    return cmd, env


def load_seed_corpus(seed_dirs: List[Path]) -> List[Tuple[str, bytes]]:
    corpus: List[Tuple[str, bytes]] = []
    seen_paths: set = set()
    for seed_dir in seed_dirs:
        if not seed_dir.exists():
            continue
        files = [seed_dir] if seed_dir.is_file() else sorted(seed_dir.rglob("*.c"))
        for p in files:
            rp = p.resolve()
            if rp in seen_paths:
                continue
            if "malformed_findings" in p.parts:
                continue
            seen_paths.add(rp)
            try:
                corpus.append((p.name, p.read_bytes()))
            except OSError:
                continue
    if not corpus:
        corpus.append(
            (
                "fallback_seed.c",
                b"int add(int a, int b) {\n    int c = a + b;\n    return c;\n}\n",
            )
        )
    return corpus


def save_artifact(
    out_dir: Path,
    subdir: str,
    tag: str,
    src_files: List[Path],
    meta: Dict[str, object],
) -> str:
    dest_root = out_dir / subdir
    dest_root.mkdir(parents=True, exist_ok=True)
    if len(src_files) == 1:
        dst_c = dest_root / f"{tag}.c"
        shutil.copy2(src_files[0], dst_c)
        dst_meta = dest_root / f"{tag}.meta.json"
        dst_meta.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
        return str(dst_c)
    else:
        wave_dir = dest_root / tag
        wave_dir.mkdir(parents=True, exist_ok=True)
        for f in src_files:
            shutil.copy2(f, wave_dir / f.name)
        (wave_dir / "meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
        return str(wave_dir)


def main() -> int:
    default_seed_dirs: List[Path] = []
    for cand in (REPO_ROOT / "tests" / "diagnostics", REPO_ROOT / "tests" / "c11_c23"):
        if cand.is_dir():
            default_seed_dirs.append(cand)
    if not default_seed_dirs:
        default_seed_dirs = [REPO_ROOT / "tests"]

    parser = argparse.ArgumentParser(
        description="Adversarial Malformed-Input Mutation Fuzzer for gpucc (C99/C11/C17/C23)."
    )
    parser.add_argument(
        "--compiler",
        choices=["gcc", "clang", "gpucc", "gpucc-client"],
        default="gcc",
        help="Target compiler (default: gcc)",
    )
    parser.add_argument(
        "--compiler-bin",
        default=None,
        help="Explicit compiler binary path override",
    )
    parser.add_argument(
        "--std",
        choices=["auto", "c99", "c11", "c17", "c23", "c2x", "gnu99", "gnu11", "gnu17", "gnu23"],
        default="auto",
        help="C standard mode: 'auto' cycles across C99/C11/C17/C23 + pedantic-errors (default: auto)",
    )
    parser.add_argument(
        "--seeds",
        type=int,
        default=200,
        help="Number of deterministic mutated seeds to run (default: 200)",
    )
    parser.add_argument(
        "--seed-start",
        type=int,
        default=0,
        help="Starting integer seed (default: 0)",
    )
    parser.add_argument(
        "--seed-dir",
        type=Path,
        default=None,
        help="Optional explicit directory of base .c files (default: tests/diagnostics + tests/c11_c23)",
    )
    parser.add_argument(
        "--strategies",
        default="all",
        help=f"Comma-separated strategy names or 'all'. Available: {', '.join(STRATEGIES.keys())}",
    )
    parser.add_argument(
        "--batch-wave",
        type=int,
        default=1,
        help="Number of mutated .c files per compiler invocation (default: 1; >1 stresses multi-TU GPU waves)",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=5.0,
        help="Per-invocation timeout in seconds (default: 5.0)",
    )
    parser.add_argument(
        "--jobs",
        "-j",
        type=int,
        default=None,
        help="Parallel worker count for gcc/clang single-TU runs (default: min(16, cpu_count) for gcc/clang, 1 for gpucc)",
    )
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=Path("/tmp/gpucc_phase3_fuzz_out"),
        help="Directory for saved crashes/ and timeouts/ artifacts (default: /tmp/gpucc_phase3_fuzz_out)",
    )
    parser.add_argument(
        "--json-out",
        type=Path,
        default=None,
        help="Write structured JSON fuzz report to this path",
    )
    parser.add_argument(
        "--daemon-sock",
        default=None,
        help="Unix socket path for gpucc-client (default: auto temp socket)",
    )
    parser.add_argument(
        "--probe-interval",
        type=int,
        default=25,
        help="Run daemon survival canary probe every M seeds for gpucc-client (default: 25)",
    )
    parser.add_argument(
        "--verbose",
        "-v",
        action="store_true",
        help="Print per-seed/wave results",
    )
    args = parser.parse_args()

    if args.strategies == "all":
        selected_strategies = list(STRATEGIES.keys())
    else:
        selected_strategies = [s.strip() for s in args.strategies.split(",") if s.strip()]
        for s in selected_strategies:
            if s not in STRATEGIES:
                print(
                    f"ERROR: unknown strategy {s!r}. Choose from: {', '.join(STRATEGIES.keys())}",
                    file=sys.stderr,
                )
                return 2

    compiler_bin = resolve_compiler_bin(args.compiler, args.compiler_bin)
    if args.compiler in ("gcc", "clang"):
        if shutil.which(compiler_bin) is None and not Path(compiler_bin).exists():
            print(f"ERROR: compiler binary not found: {compiler_bin}", file=sys.stderr)
            return 2
    else:
        if not Path(compiler_bin).exists():
            print(f"ERROR: compiler binary not found: {compiler_bin}", file=sys.stderr)
            return 2

    batch_wave = max(1, args.batch_wave)
    jobs = args.jobs
    if jobs is None:
        if args.compiler in ("gcc", "clang") and batch_wave == 1:
            jobs = min(16, os.cpu_count() or 4)
        else:
            jobs = 1
    if args.compiler in ("gpucc", "gpucc-client"):
        jobs = max(1, jobs)

    own_daemon_sock = False
    daemon_sock = args.daemon_sock
    if args.compiler == "gpucc-client" and not daemon_sock:
        daemon_sock = f"/tmp/gpucc_phase3_fuzz_daemon_{os.getpid()}.sock"
        own_daemon_sock = True

    seed_dirs = [args.seed_dir] if args.seed_dir is not None else default_seed_dirs
    corpus = load_seed_corpus(seed_dirs)
    work_dir = Path(tempfile.mkdtemp(prefix="gpucc_phase3_fuzz_work_"))
    t_start = time.monotonic()

    outcome_counts: Dict[str, int] = defaultdict(int)
    by_strategy: Dict[str, Dict[str, int]] = defaultdict(lambda: defaultdict(int))
    saved_crashes: List[str] = []
    saved_timeouts: List[str] = []
    probe_results: List[Dict[str, object]] = []
    records: List[Dict[str, object]] = []

    try:
        # Step 1: Deterministically materialize all mutated inputs
        items: List[Tuple[int, str, str, Path]] = []
        for idx in range(args.seeds):
            seed = args.seed_start + idx
            rng = random.Random(seed)
            base_name, base_bytes = corpus[rng.randrange(len(corpus))]
            strategy = selected_strategies[idx % len(selected_strategies)]
            fname = f"seed_{seed:06d}_{strategy}.c"
            mut_bytes = STRATEGIES[strategy](base_bytes, rng, fname)
            fpath = work_dir / fname
            fpath.write_bytes(mut_bytes)
            items.append((seed, strategy, base_name, fpath))

        # Step 2: Execute single-TU or batch-wave
        def exec_unit(unit_idx: int, unit_items: List[Tuple[int, str, str, Path]]) -> Dict[str, object]:
            seeds_in_unit = [x[0] for x in unit_items]
            strats_in_unit = [x[1] for x in unit_items]
            files_in_unit = [x[3] for x in unit_items]
            if len(unit_items) == 1:
                tag = f"seed_{seeds_in_unit[0]:06d}_{strats_in_unit[0]}"
            else:
                tag = f"wave_{unit_idx:04d}_s{seeds_in_unit[0]}_{seeds_in_unit[-1]}"

            unit_std_flags = pick_unit_std_flags(args.std, seeds_in_unit[0], args.compiler, compiler_bin)
            cmd, env = build_compile_cmd(
                args.compiler,
                compiler_bin,
                files_in_unit,
                work_dir,
                tag,
                daemon_sock,
                timeout_sec=args.timeout,
                std_flags=unit_std_flags,
            )
            hard_timeout = args.timeout + 3.0 if args.compiler == "gpucc-client" else args.timeout
            rc, stdout, stderr, timed_out, elapsed = run_with_timeout(cmd, hard_timeout, env=env)
            outcome, detail = classify_outcome(rc, stdout, stderr, timed_out)

            saved_path = None
            if outcome == "COMPILER_CRASH":
                meta = {
                    "tag": tag,
                    "compiler": args.compiler,
                    "seeds": seeds_in_unit,
                    "strategies": strats_in_unit,
                    "outcome": outcome,
                    "detail": detail,
                    "returncode": rc,
                    "stderr": stderr[:4000],
                    "stdout": stdout[:1000],
                }
                saved_path = save_artifact(args.out_dir, "crashes", tag, files_in_unit, meta)
            elif outcome == "TIMEOUT_DEADLOCK":
                meta = {
                    "tag": tag,
                    "compiler": args.compiler,
                    "seeds": seeds_in_unit,
                    "strategies": strats_in_unit,
                    "outcome": outcome,
                    "detail": detail,
                    "timeout_sec": args.timeout,
                    "stderr": stderr[:4000],
                }
                saved_path = save_artifact(args.out_dir, "timeouts", tag, files_in_unit, meta)

            return {
                "unit_idx": unit_idx,
                "tag": tag,
                "seeds": seeds_in_unit,
                "strategies": strats_in_unit,
                "outcome": outcome,
                "detail": detail,
                "returncode": rc,
                "duration_sec": round(elapsed, 4),
                "saved_path": saved_path,
            }

        units = [items[i : i + batch_wave] for i in range(0, len(items), batch_wave)]

        if jobs == 1 or args.compiler == "gpucc-client":
            seeds_completed = 0
            probe_counter = 0
            next_probe_at = args.probe_interval
            for u_idx, unit in enumerate(units):
                rec = exec_unit(u_idx, unit)
                records.append(rec)
                outcome = str(rec["outcome"])
                outcome_counts[outcome] += 1
                for st in set(rec["strategies"]):  # type: ignore[arg-type]
                    by_strategy[st][outcome] += 1
                if rec["saved_path"]:
                    if outcome == "COMPILER_CRASH":
                        saved_crashes.append(str(rec["saved_path"]))
                    elif outcome == "TIMEOUT_DEADLOCK":
                        saved_timeouts.append(str(rec["saved_path"]))
                        if args.compiler == "gpucc-client" and daemon_sock:
                            stop_wedged_daemon(compiler_bin, daemon_sock)
                if args.verbose or outcome in ("COMPILER_CRASH", "TIMEOUT_DEADLOCK"):
                    print(f"[{outcome:16s}] {rec['tag']} ({rec['duration_sec']}s) — {rec['detail']}")

                seeds_completed += len(unit)
                if (
                    args.compiler == "gpucc-client"
                    and daemon_sock
                    and args.probe_interval > 0
                    and seeds_completed >= next_probe_at
                ):
                    probe_counter += 1
                    p_res = run_daemon_survival_probe(
                        compiler_bin, daemon_sock, work_dir, max(args.timeout, 10.0), probe_counter
                    )
                    p_res["after_seeds"] = seeds_completed
                    probe_results.append(p_res)
                    status_str = "PASS" if p_res["passed"] else "FAIL (DAEMON POISONED)"
                    if args.verbose or not p_res["passed"]:
                        print(f"[DAEMON_PROBE    ] #{probe_counter} after {seeds_completed} seeds: {status_str}")
                    next_probe_at += args.probe_interval

            # Final end-of-run daemon survival probe
            if args.compiler == "gpucc-client" and daemon_sock:
                probe_counter += 1
                p_res = run_daemon_survival_probe(
                    compiler_bin, daemon_sock, work_dir, max(args.timeout, 10.0), probe_counter
                )
                p_res["after_seeds"] = seeds_completed
                p_res["final_probe"] = True
                probe_results.append(p_res)
                status_str = "PASS" if p_res["passed"] else "FAIL (DAEMON POISONED)"
                print(f"[DAEMON_PROBE    ] final (#{probe_counter}) after {seeds_completed} seeds: {status_str}")
        else:
            with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
                futs = [pool.submit(exec_unit, u_idx, unit) for u_idx, unit in enumerate(units)]
                for fut in concurrent.futures.as_completed(futs):
                    rec = fut.result()
                    records.append(rec)
                    outcome = str(rec["outcome"])
                    outcome_counts[outcome] += 1
                    for st in set(rec["strategies"]):  # type: ignore[arg-type]
                        by_strategy[st][outcome] += 1
                    if rec["saved_path"]:
                        if outcome == "COMPILER_CRASH":
                            saved_crashes.append(str(rec["saved_path"]))
                        elif outcome == "TIMEOUT_DEADLOCK":
                            saved_timeouts.append(str(rec["saved_path"]))
                    if args.verbose or outcome in ("COMPILER_CRASH", "TIMEOUT_DEADLOCK"):
                        print(f"[{outcome:16s}] {rec['tag']} ({rec['duration_sec']}s) — {rec['detail']}")
    finally:
        if own_daemon_sock and daemon_sock:
            stop_wedged_daemon(compiler_bin, daemon_sock)
        shutil.rmtree(work_dir, ignore_errors=True)

    total_time = time.monotonic() - t_start
    records.sort(key=lambda r: int(r["unit_idx"]))  # type: ignore[arg-type]

    probe_failures = sum(1 for p in probe_results if not p["passed"])

    print("\n=== Malformed-Input Fuzzer Summary ===")
    print(
        f"Compiler: {args.compiler} ({compiler_bin}) | Std: {args.std} | Corpus: {len(corpus)} files | "
        f"Seeds: {args.seeds} (start={args.seed_start}, batch_wave={batch_wave}) | Time: {total_time:.2f}s"
    )
    print(
        f"CLEAN_REJECT: {outcome_counts['CLEAN_REJECT']}  "
        f"VERIFY_REJECT: {outcome_counts['VERIFY_REJECT']}  "
        f"SILENT_ACCEPT: {outcome_counts['SILENT_ACCEPT']}  "
        f"COMPILER_CRASH: {outcome_counts['COMPILER_CRASH']}  "
        f"TIMEOUT_DEADLOCK: {outcome_counts['TIMEOUT_DEADLOCK']}"
    )
    if probe_results:
        print(
            f"Daemon Probes: {len(probe_results)} total, "
            f"{len(probe_results) - probe_failures} passed, {probe_failures} failed"
        )

    print("\nPer-Strategy Breakdown:")
    for st in selected_strategies:
        c = by_strategy[st]
        print(
            f"  {st:34s}: "
            f"CLEAN={c['CLEAN_REJECT']:3d}  VERIFY={c['VERIFY_REJECT']:3d}  "
            f"ACCEPT={c['SILENT_ACCEPT']:3d}  CRASH={c['COMPILER_CRASH']:3d}  "
            f"TIMEOUT={c['TIMEOUT_DEADLOCK']:3d}"
        )

    if saved_crashes:
        print(f"\nSaved {len(saved_crashes)} crash reproducer(s) under {args.out_dir / 'crashes'}")
    if saved_timeouts:
        print(f"Saved {len(saved_timeouts)} timeout reproducer(s) under {args.out_dir / 'timeouts'}")

    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "compiler": args.compiler,
            "compiler_bin": compiler_bin,
            "seeds": args.seeds,
            "seed_start": args.seed_start,
            "batch_wave": batch_wave,
            "timeout_sec": args.timeout,
            "duration_sec": round(total_time, 4),
            "outcomes": {
                k: outcome_counts[k]
                for k in (
                    "CLEAN_REJECT",
                    "VERIFY_REJECT",
                    "SILENT_ACCEPT",
                    "COMPILER_CRASH",
                    "TIMEOUT_DEADLOCK",
                )
            },
            "by_strategy": {
                st: {
                    k: by_strategy[st][k]
                    for k in (
                        "CLEAN_REJECT",
                        "VERIFY_REJECT",
                        "SILENT_ACCEPT",
                        "COMPILER_CRASH",
                        "TIMEOUT_DEADLOCK",
                    )
                }
                for st in selected_strategies
            },
            "saved_crashes": saved_crashes,
            "saved_timeouts": saved_timeouts,
            "daemon_probes": probe_results,
            "daemon_probe_failures": probe_failures,
        }
        args.json_out.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
        print(f"Wrote JSON report to {args.json_out}")

    ok = (
        outcome_counts["COMPILER_CRASH"] == 0
        and outcome_counts["TIMEOUT_DEADLOCK"] == 0
        and probe_failures == 0
    )
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
