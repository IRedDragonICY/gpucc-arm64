#!/usr/bin/env python3
"""
asm_diff_audit.py — Automated AArch64 side-by-side assembly & anti-pattern
gap analyzer comparing gpucc -O3 vs reference clang -O3 ELFs/objects.

Usage:
  python3 lab/gpucc/tools/asm_diff_audit.py \
      --gpucc /tmp/gpucc_bench/zstd_gpucc_w20_20 \
      --clang /tmp/gpucc_bench/zstd_clang \
      --symbols ZSTD_compressBlock_doubleFast_noDict_generic,ZSTD_decodeSequence,ZSTD_encodeSequences_body,ZSTD_splitBlock_byChunks,ZSTD_execSequence \
      --weights 35.65,13.60,12.74,10.28,7.39

  python3 lab/gpucc/tools/asm_diff_audit.py \
      --gpucc /tmp/gpucc_bench/bench_sqlite_gpucc_w20 \
      --clang /tmp/gpucc_bench/bench_sqlite_clang \
      --symbols sqlite3VdbeExec,vdbeSorterCompareInt,vdbeSorterMerge,btreeParseCellPtr,sqlite3VdbeSerialGet \
      --weights 43.46,22.63,6.80,3.23,2.51
"""

import argparse
import re
import subprocess
import sys
from collections import Counter, defaultdict

INSN_RE = re.compile(r"^\s*([0-9a-f]+):\s+([0-9a-f]{8})\s+(\S+)\s*(.*)$")
SYM_HDR_RE = re.compile(r"^[0-9a-f]+\s+<([^>]+)>:$")
STACK_MEM_RE = re.compile(r"\[(x29|sp)\b")
STACK_SLOT_RE = re.compile(r"\[(x29|sp)(?:,\s*#(-?0x[0-9a-f]+|-?\d+))?\]")
CALLEE_REG_RE = re.compile(r"\bx(19|20|21|22|23|24|25|26|27|28)\b")
IMM_RE = re.compile(r"#(-?0x[0-9a-f]+|-?\d+)")


def parse_objdump_symbol(elf_path: str, sym: str, objdump: str) -> list[tuple[int, str, str]]:
    """Return list of (addr, mnemonic, operands) for a single symbol."""
    cmd = [objdump, "-d", f"--disassemble={sym}", elf_path]
    out = subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL)
    insns = []
    in_sym = False
    for line in out.splitlines():
        hm = SYM_HDR_RE.match(line)
        if hm:
            in_sym = (hm.group(1) == sym)
            continue
        if not in_sym:
            continue
        m = INSN_RE.match(line)
        if m:
            addr = int(m.group(1), 16)
            mnem = m.group(3)
            ops = m.group(4).split("//")[0].strip()
            insns.append((addr, mnem, ops))
    return insns


def parse_imm(text: str) -> int | None:
    m = IMM_RE.search(text)
    if not m:
        return None
    try:
        return int(m.group(1), 0)
    except ValueError:
        return None


def first_reg(ops: str) -> str:
    return ops.split(",")[0].strip() if ops else ""


def split_ops(ops: str) -> list[str]:
    # Split operands outside brackets
    parts, cur, depth = [], [], 0
    for ch in ops:
        if ch == "[":
            depth += 1
        elif ch == "]":
            depth -= 1
        elif ch == "," and depth == 0:
            parts.append("".join(cur).strip())
            cur = []
            continue
        cur.append(ch)
    if cur:
        parts.append("".join(cur).strip())
    return parts


def classify_func(insns: list[tuple[int, str, str]]) -> dict:
    cats = Counter()
    motifs = Counter()
    examples = defaultdict(list)

    n = len(insns)
    cats["total"] = n

    for i, (addr, op, ops) in enumerate(insns):
        args = split_ops(ops)
        is_load = op.startswith("ld")
        is_store = op.startswith("st")
        is_stack = bool(STACK_MEM_RE.search(ops))

        if is_load:
            cats["stk_ldr" if is_stack else "mem_ldr"] += 1
        elif is_store:
            cats["stk_str" if is_stack else "mem_str"] += 1
        elif op == "mov" and "#" not in ops:
            cats["mov_rr"] += 1
        elif op in ("mov", "movz", "movn", "movk"):
            cats["mov_imm"] += 1
        elif op in ("sxtw", "sxtb", "sxth", "uxtb", "uxth", "bfxil", "bfi", "ubfx", "sbfx"):
            cats["ext_bfm"] += 1
        elif op.startswith("b") or op in ("cbz", "cbnz", "tbz", "tbnz", "ret", "br", "blr", "bl"):
            cats["branch_call"] += 1
        elif op in ("cmp", "cmn", "tst"):
            cats["cmp_tst"] += 1
        elif op == "adrp":
            cats["adrp"] += 1
        else:
            cats["alu_other"] += 1

        # Callee-saved spill/restore in prologue/epilogue
        if (is_store or is_load) and is_stack and CALLEE_REG_RE.search(ops):
            if i < 16 or i >= max(0, n - 16):
                cats["callee_spill"] += 1

        # ---- Anti-pattern motif detection ----

        # 1. mov xA, xB; mov xC, xA (redundant copy chain)
        if op == "mov" and "#" not in ops and len(args) == 2 and i + 1 < n:
            _, op1, ops1 = insns[i + 1]
            a1 = split_ops(ops1)
            if op1 == "mov" and "#" not in ops1 and len(a1) == 2 and a1[1] == args[0]:
                motifs["mov_mov_chain"] += 1
                if len(examples["mov_mov_chain"]) < 3:
                    examples["mov_mov_chain"].append(f"{addr:x}: {op} {ops} ; {op1} {ops1}")

        # 2. mov xT, xS; cmp/tst xT, ... (unfused copy before compare)
        if op == "mov" and "#" not in ops and len(args) == 2 and i + 1 < n:
            _, op1, ops1 = insns[i + 1]
            a1 = split_ops(ops1)
            if op1 in ("cmp", "cmn", "tst") and args[0] in a1:
                motifs["mov_before_cmp"] += 1
                if len(examples["mov_before_cmp"]) < 3:
                    examples["mov_before_cmp"].append(f"{addr:x}: {op} {ops} ; {op1} {ops1}")

        # 3. and w/x, ..., #63/#31 or and wD, wK, wV followed within 2 insns by lsl/lsr/asr
        if op == "and" and len(args) == 3:
            dst = args[0]
            for k in range(i + 1, min(n, i + 4)):
                _, opk, opsk = insns[k]
                ak = split_ops(opk and opsk or "")
                if opk in ("lsl", "lsr", "asr") and len(ak) == 3:
                    # shift count reg matches dst (w/x alias)
                    if ak[2][1:] == dst[1:]:
                        motifs["redundant_shift_mask"] += 1
                        if len(examples["redundant_shift_mask"]) < 3:
                            examples["redundant_shift_mask"].append(f"{addr:x}: {op} {ops} -> {opk} {opsk}")
                        break
                if ak and ak[0] == dst:
                    break

        # 4. Two-step constant offset add chain: add rA, rB, #c1 ; ... ; add rA, rA, #c2
        if op == "add" and len(args) == 3 and "#" in args[2]:
            dst = args[0]
            for k in range(i + 1, min(n, i + 5)):
                _, opk, opsk = insns[k]
                ak = split_ops(opsk)
                if opk in ("add", "sub") and len(ak) == 3 and ak[0] == dst and ak[1] == dst and "#" in ak[2]:
                    motifs["add_imm_chain"] += 1
                    if len(examples["add_imm_chain"]) < 3:
                        examples["add_imm_chain"].append(f"{addr:x}: {op} {ops} ; {opk} {opsk}")
                    break
                if ak and (ak[0] == dst or opk.startswith("b") or opk in ("cbz", "cbnz", "tbz", "tbnz")):
                    break

        # 5. mov xT, xE; ldr/str ..., [xT, ...] (unfused ext-reg base pointer copy)
        if op == "mov" and "#" not in ops and len(args) == 2 and args[0].startswith("x") and args[1].startswith("x"):
            dst = args[0]
            for k in range(i + 1, min(n, i + 4)):
                _, opk, opsk = insns[k]
                if (opk.startswith("ld") or opk.startswith("st")) and f"[{dst}" in opsk:
                    motifs["mov_base_before_mem"] += 1
                    if len(examples["mov_base_before_mem"]) < 3:
                        examples["mov_base_before_mem"].append(f"{addr:x}: {op} {ops} ; {opk} {opsk}")
                    break
                ak = split_ops(opsk)
                if ak and ak[0] == dst:
                    break

        # 6. Stack store immediately followed by reload of same slot within 6 insns
        if is_store and is_stack and op in ("str", "stur", "strb", "sturb", "strh", "sturh"):
            sm = STACK_SLOT_RE.search(ops)
            if sm:
                slot = sm.group(0)
                for k in range(i + 1, min(n, i + 7)):
                    _, opk, opsk = insns[k]
                    if opk.startswith("b") or opk in ("cbz", "cbnz", "tbz", "tbnz", "bl", "blr", "ret"):
                        break
                    if opk.startswith("st") and slot in opsk:
                        break
                    if opk.startswith("ld") and slot in opsk:
                        motifs["stk_store_reload_6"] += 1
                        if len(examples["stk_store_reload_6"]) < 3:
                            examples["stk_store_reload_6"].append(f"{addr:x}: {op} {ops} -> {opk} {opsk}")
                        break

        # 7. sxtw xT, wS; add/sub/mov/bfxil/cbz (sign-extend overhead)
        if op == "sxtw" and len(args) == 2 and i + 1 < n:
            _, op1, ops1 = insns[i + 1]
            if op1 == "mov" and args[0] in ops1:
                motifs["sxtw_then_mov"] += 1
                if len(examples["sxtw_then_mov"]) < 3:
                    examples["sxtw_then_mov"].append(f"{addr:x}: {op} {ops} ; {op1} {ops1}")
            elif i + 2 < n and insns[i + 2][1] == "bfxil" and args[0] in insns[i + 2][2]:
                motifs["sxtw_alu_bfxil"] += 1
                if len(examples["sxtw_alu_bfxil"]) < 3:
                    examples["sxtw_alu_bfxil"].append(f"{addr:x}: {op} {ops} ; {op1} {ops1} ; {insns[i+2][1]} {insns[i+2][2]}")

        # 8. Unconditional branch diamond for simple mov (CSEL candidate)
        if op.startswith("b.") and i + 4 < n:
            _, o1, a1 = insns[i + 1]
            _, o2, a2 = insns[i + 2]
            _, o3, a3 = insns[i + 3]
            if o2 == "b" and o1 in ("mov", "movn", "movz", "add", "sub") and o3 in ("mov", "movn", "movz"):
                if first_reg(a1) == first_reg(a3):
                    motifs["csel_diamond"] += 1
                    if len(examples["csel_diamond"]) < 3:
                        examples["csel_diamond"].append(f"{addr:x}: {op} ; {o1} {a1} ; b ; {o3} {a3}")

        # 9. udiv with constant power-of-2
        if op == "udiv":
            motifs["udiv"] += 1
            if len(examples["udiv"]) < 2:
                examples["udiv"].append(f"{addr:x}: {op} {ops}")

    return {"cats": cats, "motifs": motifs, "examples": examples}


def main():
    ap = argparse.ArgumentParser(description="Side-by-side AArch64 gpucc vs clang -O3 gap auditor")
    ap.add_argument("--gpucc", required=True, help="Path to gpucc-compiled ELF or .o")
    ap.add_argument("--clang", required=True, help="Path to clang-compiled ELF or .o")
    ap.add_argument("--symbols", required=True, help="Comma-separated symbol names")
    ap.add_argument("--weights", default="", help="Comma-separated simpleperf %% weights matching symbols")
    ap.add_argument("--objdump", default="aarch64-linux-gnu-objdump")
    ap.add_argument("--examples", action="store_true", help="Print sample anti-pattern addresses/instructions")
    args = ap.parse_args()

    syms = [s.strip() for s in args.symbols.split(",") if s.strip()]
    weights = [float(w) for w in args.weights.split(",") if w.strip()] if args.weights else [1.0] * len(syms)
    if len(weights) < len(syms):
        weights.extend([1.0] * (len(syms) - len(weights)))

    print(f"{'Symbol':<44} {'Wt%':>5} | {'gpucc':>6} {'clang':>6} {'Ratio':>6} | {'stkL':>5} {'stkS':>5} {'movRR':>5} {'extB':>5} {'csSp':>4}")
    print("-" * 116)

    agg_cat_gap = Counter()
    agg_motif_score = defaultdict(float)
    agg_motif_cnt = Counter()
    agg_examples = defaultdict(list)

    for sym, wt in zip(syms, weights):
        g_ins = parse_objdump_symbol(args.gpucc, sym, args.objdump)
        c_ins = parse_objdump_symbol(args.clang, sym, args.objdump)
        g = classify_func(g_ins)
        c = classify_func(c_ins)
        gc, cc = g["cats"], c["cats"]

        gt, ct = gc["total"], cc["total"]
        ratio = f"{gt/ct:.2f}x" if ct > 0 else ("inlined" if gt > 0 else "0/0")
        print(
            f"{sym[:44]:<44} {wt:5.1f} | {gt:6d} {ct:6d} {ratio:>6} | "
            f"{gc['stk_ldr']-cc['stk_ldr']:+5d} {gc['stk_str']-cc['stk_str']:+5d} "
            f"{gc['mov_rr']-cc['mov_rr']:+5d} {gc['ext_bfm']-cc['ext_bfm']:+5d} "
            f"{gc['callee_spill']-cc['callee_spill']:+4d}"
        )

        for k in ("stk_ldr", "stk_str", "mov_rr", "mov_imm", "ext_bfm", "branch_call", "cmp_tst", "alu_other", "callee_spill"):
            diff = gc[k] - cc[k]
            if diff > 0 and gt > 0:
                agg_cat_gap[k] += wt * (diff / gt)

        for mk, mv in g["motifs"].items():
            cmv = c["motifs"].get(mk, 0)
            excess = max(0, mv - cmv)
            if excess > 0 and gt > 0:
                agg_motif_score[mk] += wt * (excess / gt)
                agg_motif_cnt[mk] += excess
                if len(agg_examples[mk]) < 4:
                    for ex in g["examples"][mk][:2]:
                        agg_examples[mk].append(f"[{sym}] {ex}")

    print("\n=== Weighted Instruction Gap Breakdown (estimated % of total dynamic instructions) ===")
    for k, score in sorted(agg_cat_gap.items(), key=lambda x: -x[1]):
        print(f"  {k:<18} ~{score:5.2f}% of workload")

    print("\n=== Ranked Actionable Anti-Pattern Motifs (highest ROI first) ===")
    for mk, score in sorted(agg_motif_score.items(), key=lambda x: -x[1]):
        print(f"  {mk:<24} count={agg_motif_cnt[mk]:4d}   weighted_impact={score:5.2f}%")
        if args.examples:
            for ex in agg_examples[mk][:3]:
                print(f"      -> {ex}")


if __name__ == "__main__":
    main()
