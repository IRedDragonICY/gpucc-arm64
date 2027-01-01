#include "common.cuh"
#include "gpu_x86_enc.cuh"
#include "gpu_types.cuh"
#define k_arch_d_opt_regalloc k_arch_d_opt_regalloc_opt_unused
#define k_arch_d_lower_x86    k_arch_d_lower_x86_opt_unused
#include "gpu_ir.cuh"
#undef k_arch_d_opt_regalloc
#undef k_arch_d_lower_x86

// ============================================================
// Kernel D2-OPT: Multi-Level GPU Optimizer (-O1 / -O2 / -O3)
// -O1: Expression-stack reg promotion + Peephole + Strength reduction + Loop latch fusion
// -O2: Leaf extra regalloc (R8..R10) + Copy propagation + Direct accumulator fusion
// -O3: Canonical counted-loop 4x unrolling (target-agnostic x86-64 & AArch64!)
// ============================================================

__device__ __forceinline__ bool is_barrier_or_cf(uint8_t op) {
    return op == IR_JMP || op == IR_JCC || op == IR_CALL_SYM || op == IR_CALL_R64 ||
           op == IR_RET || op == IR_LEAVE || op == IR_PROLOGUE_SUB_RSP ||
           op == IR_ASM_BARRIER || op == IR_INLINE_ASM || op == IR_CLABEL ||
           op == IR_RAW_BYTES || op == IR_UD2;
}

__device__ __forceinline__ uint16_t op_touched_gprs(const IrOp& o) {
    uint8_t op = o.op;
    if (op == IR_NOP || op == IR_JMP || op == IR_JCC || op == IR_UD2 ||
        op == IR_CLABEL || op == IR_ASM_BARRIER) return 0u;
    if (op == IR_CALL_SYM || op == IR_CALL_R64 || op == IR_RET || op == IR_LEAVE ||
        op == IR_INLINE_ASM || op == IR_RAW_BYTES) return 0xFFFFu;
    if (op == IR_REP_MOVSB || op == IR_REP_STOSB)
        return (1u << RDI) | (1u << RSI) | (1u << RCX) | (1u << RAX);
    if (op == IR_CQO || op == IR_CDQ)
        return (1u << RAX) | (1u << RDX);
    if (op == IR_IDIV64 || op == IR_DIV64 || op == IR_MUL64 || op == IR_IDIV32 || op == IR_DIV32)
        return (1u << RAX) | (1u << RDX) | (1u << (o.r1 & 15u));
    if (op == IR_SHL_CL64 || op == IR_SHR_CL64 || op == IR_SAR_CL64 ||
        op == IR_SHL_CL32 || op == IR_SHR_CL32 || op == IR_SAR_CL32)
        return (1u << RCX) | (1u << (o.r1 & 15u));
    if (op == IR_SETCC)
        return (1u << (o.r2 & 15u));
    if (op == IR_MOVSD_RR || op == IR_MOVSS_RR || op == IR_ADDSD || op == IR_SUBSD ||
        op == IR_MULSD || op == IR_DIVSD || op == IR_ADDSS || op == IR_SUBSS ||
        op == IR_MULSS || op == IR_DIVSS || op == IR_UCOMISD || op == IR_UCOMISS ||
        op == IR_PXOR_XX || op == IR_CVTSS2SD || op == IR_CVTSD2SS)
        return 0u;
    if (op == IR_MOVSD_XM || op == IR_MOVSS_XM || op == IR_MOVQ_XR || op == IR_MOVD_XR ||
        op == IR_CVTSI2SD64 || op == IR_CVTSI2SS64)
        return (1u << (o.r2 & 15u));
    if (op == IR_MOVSD_MX || op == IR_MOVSS_MX || op == IR_MOVQ_RX || op == IR_MOVD_RX ||
        op == IR_CVTTSD2SI64 || op == IR_CVTTSS2SI64)
        return (1u << (o.r1 & 15u));
    if (op == IR_PUSH || op == IR_POP || op == IR_PROLOGUE_SUB_RSP ||
        op == IR_MOV_RI64 || op == IR_MOV_RI32 ||
        op == IR_LEA_RIP_RELOC || op == IR_MOV_RIP_GOT || op == IR_MOV_SYM_32S ||
        op == IR_ADD_RI64 || op == IR_OR_RI64 || op == IR_AND_RI64 || op == IR_SUB_RI64 ||
        op == IR_XOR_RI64 || op == IR_CMP_RI64 ||
        op == IR_ADD_RI32 || op == IR_OR_RI32 || op == IR_AND_RI32 || op == IR_SUB_RI32 ||
        op == IR_XOR_RI32 || op == IR_CMP_RI32 ||
        op == IR_NEG64 || op == IR_NOT64 || op == IR_NEG32 || op == IR_NOT32 ||
        op == IR_SHL_I64 || op == IR_SHR_I64 || op == IR_SAR_I64 ||
        op == IR_BSWAP32 || op == IR_BSWAP64)
        return (1u << (o.r1 & 15u));
    return (1u << (o.r1 & 15u)) | (1u << (o.r2 & 15u));
}

__device__ __forceinline__ uint16_t op_written_gprs(const IrOp& o) {
    uint8_t op = o.op;
    if (op == IR_NOP || op == IR_JMP || op == IR_JCC || op == IR_UD2 ||
        op == IR_CLABEL || op == IR_ASM_BARRIER ||
        op == IR_CMP_RR64 || op == IR_CMP_RR32 || op == IR_TEST_RR64 || op == IR_TEST_RR32 ||
        op == IR_CMP_RI64 || op == IR_CMP_RI32 ||
        op == IR_MOV_MR64 || op == IR_MOV_MR32 || op == IR_MOV_MR16 || op == IR_MOV_MR8 ||
        op == IR_MOVSD_MX || op == IR_MOVSS_MX ||
        op == IR_MOVSD_RR || op == IR_MOVSS_RR || op == IR_ADDSD || op == IR_SUBSD ||
        op == IR_MULSD || op == IR_DIVSD || op == IR_ADDSS || op == IR_SUBSS ||
        op == IR_MULSS || op == IR_DIVSS || op == IR_UCOMISD || op == IR_UCOMISS ||
        op == IR_PXOR_XX || op == IR_CVTSS2SD || op == IR_CVTSD2SS ||
        op == IR_MOVSD_XM || op == IR_MOVSS_XM || op == IR_MOVQ_XR || op == IR_MOVD_XR ||
        op == IR_CVTSI2SD64 || op == IR_CVTSI2SS64) return 0u;
    if (op == IR_PUSH || op == IR_PROLOGUE_SUB_RSP) return (1u << RSP);
    if (op == IR_POP) return (1u << RSP) | (1u << (o.r1 & 15u));
    if (op == IR_CALL_SYM || op == IR_CALL_R64 || op == IR_RET || op == IR_LEAVE ||
        op == IR_INLINE_ASM || op == IR_RAW_BYTES) return 0xFFFFu;
    if (op == IR_REP_MOVSB || op == IR_REP_STOSB) return (1u << RDI) | (1u << RSI) | (1u << RCX);
    if (op == IR_CQO || op == IR_CDQ) return (1u << RDX);
    if (op == IR_IDIV64 || op == IR_DIV64 || op == IR_MUL64 || op == IR_IDIV32 || op == IR_DIV32)
        return (1u << RAX) | (1u << RDX);
    if (op == IR_SETCC) return (1u << (o.r2 & 15u));
    return (1u << (o.r1 & 15u));
}

__device__ __forceinline__ bool is_prom_or_leaf_reg(uint8_t r, uint16_t leaf_mask) {
    return r == RBX || r == R12 || r == R13 || r == R14 || r == R15 || ((leaf_mask & (1u << r)) != 0u);
}

__device__ __forceinline__ int next_non_nop(const IrOp* ops, uint32_t n, uint32_t from) {
    for (uint32_t k = from; k < n; k++) {
        if (ops[k].op != IR_NOP) return (int)k;
    }
    return -1;
}

__device__ __forceinline__ bool is_reg_dead_at(const IrOp* ops, uint32_t n, uint32_t start_idx, uint8_t reg) {
    uint32_t cur = start_idx;
    int non_nop_steps = 0;
    while (non_nop_steps < 24 && cur < n) {
        const IrOp& o = ops[cur];
        uint8_t op = o.op;
        if (op == IR_NOP) { cur++; continue; }
        non_nop_steps++;
        if (op == IR_JMP) {
            if (o.imm < n) { cur = (uint32_t)o.imm; continue; }
            return false;
        }
        if (op == IR_RET || op == IR_LEAVE) {
            return (reg != RAX && reg != RBP && reg != RSP &&
                    reg != RBX && reg != R12 && reg != R13 && reg != R14 && reg != R15);
        }
        if (op == IR_MOV_RI64 || op == IR_MOV_RI32 || op == IR_LEA_RIP_RELOC ||
            op == IR_MOV_RIP_GOT || op == IR_MOV_SYM_32S) {
            if (o.r1 == reg) return true;
        } else if (op == IR_MOV_RR64 || op == IR_MOV_RR32 || op == IR_MOVSXD_RR ||
                   op == IR_MOVSX_RR8 || op == IR_MOVZX_RR8 || op == IR_MOVSX_RR16 || op == IR_MOVZX_RR16 ||
                   op == IR_MOV_RM64 || op == IR_MOV_RM32 || op == IR_MOVSXD_RM ||
                   op == IR_MOVSX_RM8 || op == IR_MOVZX_RM8 || op == IR_MOVSX_RM16 || op == IR_MOVZX_RM16 ||
                   op == IR_LEA) {
            if (o.r2 == reg) return false;
            if (o.r1 == reg) return true;
        } else {
            if (op_touched_gprs(o) & (1u << reg)) return false;
        }
        if (is_barrier_or_cf(op)) return false;
        cur++;
    }
    return false;
}

__device__ void opt_o3_single_func(
    uint32_t jid,
    IrOp* __restrict__ d_ir_arena,
    IrFuncMeta* __restrict__ d_meta,
    uint32_t* __restrict__ d_ir_bump,
    uint32_t ir_arena_cap,
    uint32_t opt_level)
{
    IrFuncMeta& fm = d_meta[jid];
    uint32_t n = fm.ir_len;
    if (n < 4u || n > 16384u) return;
    IrOp* ops = d_ir_arena + fm.ir_off;

    bool has_call = false;
    bool has_rep  = false;
    uint16_t func_touched_gprs = 0u;
    for (uint32_t i = 0; i < n; i++) {
        uint8_t op = ops[i].op;
        if (op == IR_INLINE_ASM || op == IR_ASM_BARRIER || op == IR_RAW_BYTES) return;
        if (op == IR_CALL_SYM || op == IR_CALL_R64) has_call = true;
        if (op == IR_REP_MOVSB || op == IR_REP_STOSB) has_rep = true;
        func_touched_gprs |= op_touched_gprs(ops[i]);
    }

    // Rebuild branch target bit (flags & 1u) accurately
    for (uint32_t i = 0; i < n; i++) ops[i].flags &= ~1u;
    for (uint32_t i = 0; i < n; i++) {
        uint8_t op = ops[i].op;
        if ((op == IR_JMP || op == IR_JCC) && ops[i].imm < n) {
            ops[(uint32_t)ops[i].imm].flags |= 1u;
        }
    }

    // ========================================================
    // STAGE 2A (-O2+): Leaf-Function Extra Register Allocation!
    // ========================================================
    uint16_t leaf_prom_mask = 0u;
    if (opt_level >= 2u && !has_call && !has_rep) {
        uint8_t avail_regs[3];
        int navail = 0;
        static const uint8_t LEAF_CANDS[3] = { R10, R9, R8 };
        for (int c = 0; c < 3; c++) {
            if ((func_touched_gprs & (1u << LEAF_CANDS[c])) == 0u) {
                avail_regs[navail++] = LEAF_CANDS[c];
            }
        }
        if (navail > 0) {
            int32_t c_disp[32];
            uint8_t c_kind[32];
            uint16_t c_uses[32];
            int nc = 0;
            bool has_untracked_lea = false;
            int32_t lea_d[16], lea_s[16];
            int nlea = 0;

            for (uint32_t i = 0; i < n; i++) {
                const IrOp& o = ops[i];
                uint8_t op = o.op;
                if (op == IR_NOP || (o.flags & 0x30u) != 0) continue;
                int32_t d = (int32_t)(int64_t)o.imm;
                if (d >= 0) continue;
                if (op == IR_LEA && o.r2 == RBP) {
                    if (nlea < 16) { lea_d[nlea] = d; lea_s[nlea] = o.aux ? (int32_t)o.aux : 1024; nlea++; }
                    else has_untracked_lea = true;
                    continue;
                }
                uint8_t rk = 0;
                if (op == IR_MOV_RM64 && o.r2 == RBP) rk = 1;
                else if (op == IR_MOV_MR64 && o.r1 == RBP) rk = 1;
                else if (op == IR_MOVSXD_RM && o.r2 == RBP) rk = 2;
                else if (op == IR_MOV_RM32 && o.r2 == RBP) rk = 3;
                else if (op == IR_MOV_MR32 && o.r1 == RBP) rk = 4;
                else if ((op == IR_MOVSX_RM8 || op == IR_MOVZX_RM8 || op == IR_MOVSX_RM16 || op == IR_MOVZX_RM16 ||
                          op == IR_MOVSD_XM || op == IR_MOVSS_XM) && o.r2 == RBP) rk = 255;
                else if ((op == IR_MOV_MR8 || op == IR_MOV_MR16 || op == IR_MOVSD_MX || op == IR_MOVSS_MX) &&
                         o.r1 == RBP) rk = 255;
                else continue;

                int idx = -1;
                for (int k = 0; k < nc; k++) { if (c_disp[k] == d) { idx = k; break; } }
                if (idx < 0) {
                    if (nc >= 32) continue;
                    idx = nc++;
                    c_disp[idx] = d; c_kind[idx] = rk; c_uses[idx] = 1;
                } else {
                    uint8_t ck = c_kind[idx];
                    if (ck == 255 || rk == 255) c_kind[idx] = 255;
                    else if (ck == 4 && (rk == 2 || rk == 3)) c_kind[idx] = rk;
                    else if (rk == 4 && (ck == 2 || ck == 3)) c_kind[idx] = ck;
                    else if (ck != rk) c_kind[idx] = 255;
                    if (c_uses[idx] < 60000) c_uses[idx]++;
                }
            }
            if (!has_untracked_lea) {
                for (int k = 0; k < nc; k++) {
                    if (c_kind[k] == 255) continue;
                    for (int l = 0; l < nlea; l++) {
                        if (c_disp[k] < lea_d[l] + lea_s[l] && c_disp[k] + 8 > lea_d[l]) {
                            c_kind[k] = 255; break;
                        }
                    }
                }
                int32_t lprom_disp[3];
                uint8_t lprom_kind[3];
                uint8_t lprom_reg[3];
                int nlprom = 0;
                for (int a = 0; a < navail; a++) {
                    int best = -1;
                    uint16_t best_u = 1;
                    for (int k = 0; k < nc; k++) {
                        if (c_kind[k] >= 1 && c_kind[k] <= 3 && c_uses[k] > best_u) {
                            best_u = c_uses[k]; best = k;
                        }
                    }
                    if (best < 0) break;
                    lprom_disp[nlprom] = c_disp[best];
                    lprom_kind[nlprom] = c_kind[best];
                    lprom_reg[nlprom]  = avail_regs[a];
                    leaf_prom_mask |= (1u << avail_regs[a]);
                    c_kind[best] = 254;
                    nlprom++;
                }
                if (nlprom > 0) {
                    for (uint32_t i = 0; i < n; i++) {
                        IrOp& o = ops[i];
                        if ((o.flags & 0x30u) != 0) continue;
                        if ((o.op == IR_MOV_RM64 || o.op == IR_MOVSXD_RM || o.op == IR_MOV_RM32) && o.r2 == RBP) {
                            int32_t d = (int32_t)(int64_t)o.imm;
                            for (int r = 0; r < nlprom; r++) {
                                if (lprom_disp[r] == d) {
                                    uint8_t pr = lprom_reg[r];
                                    if (o.op == IR_MOV_RM64) o = {IR_MOV_RR64, o.r1, pr, o.flags, 0, 0};
                                    else if (o.op == IR_MOVSXD_RM) o = {IR_MOVSXD_RR, o.r1, pr, o.flags, 0, 0};
                                    else o = {IR_MOV_RR32, o.r1, pr, o.flags, 0, 0};
                                    break;
                                }
                            }
                        } else if ((o.op == IR_MOV_MR64 || o.op == IR_MOV_MR32) && o.r1 == RBP) {
                            int32_t d = (int32_t)(int64_t)o.imm;
                            for (int r = 0; r < nlprom; r++) {
                                if (lprom_disp[r] == d) {
                                    uint8_t pr = lprom_reg[r];
                                    if (o.op == IR_MOV_MR64) o = {IR_MOV_RR64, pr, o.r2, o.flags, 0, 0};
                                    else if (lprom_kind[r] == 2) o = {IR_MOVSXD_RR, pr, o.r2, o.flags, 0, 0};
                                    else o = {IR_MOV_RR32, pr, o.r2, o.flags, 0, 0};
                                    break;
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ========================================================
    // STAGE 1A (-O1+): Expression-Stack PUSH/POP -> Scratch Reg Pool!
    // ========================================================
    static const uint8_t SCRATCH_POOL[6] = { R8, R9, R10, RDI, RSI, RDX };
    uint32_t stk_idx[16];
    uint8_t  stk_depth = 0;
    for (uint32_t i = 0; i < n; i++) {
        IrOp& o = ops[i];
        uint8_t op = o.op;
        if (op == IR_NOP) continue;
        if ((o.flags & 1u) || is_barrier_or_cf(op) ||
            ((op == IR_SUB_RI64 || op == IR_ADD_RI64 || op == IR_AND_RI64) && o.r1 == RSP)) {
            stk_depth = 0;
            continue;
        }
        if (op == IR_PUSH && o.r1 == RAX && i > 0u) {
            if (stk_depth < 16u) stk_idx[stk_depth++] = i;
            else stk_depth = 0;
        } else if (op == IR_POP && stk_depth > 0u) {
            uint32_t p_idx = stk_idx[--stk_depth];
            uint8_t pop_dst = o.r1;
            uint16_t used_mask = (1u << RAX) | (1u << RBP) | (1u << RSP) | leaf_prom_mask;
            bool span_ok = true;
            for (uint32_t k = p_idx + 1u; k < i; k++) {
                if ((ops[k].flags & 1u) || is_barrier_or_cf(ops[k].op)) { span_ok = false; break; }
                uint16_t tm = op_touched_gprs(ops[k]);
                if (tm & (1u << RSP)) { span_ok = false; break; }
                used_mask |= tm;
            }
            if (span_ok) {
                uint8_t chosen = 255u;
                for (int s = 0; s < 6; s++) {
                    uint8_t cand = SCRATCH_POOL[s];
                    if ((used_mask & (1u << cand)) == 0u) {
                        chosen = cand;
                        break;
                    }
                }
                if (chosen != 255u) {
                    ops[p_idx] = {IR_MOV_RR64, chosen, RAX, ops[p_idx].flags, 0, 0};
                    ops[i]     = {IR_MOV_RR64, pop_dst, chosen, ops[i].flags, 0, 0};
                }
            }
        } else if (op == IR_PUSH || op == IR_POP) {
            stk_depth = 0;
        }
    }

    // ========================================================
    // STAGE 1B/2B (-O1+ / -O2+): Multi-Pass Peephole, Strength Reduction,
    // Accumulator Fusion & Loop-Header/Latch Compression!
    // ========================================================
    int npasses = (opt_level >= 2u) ? 4 : 2;
    for (int pass = 0; pass < npasses; pass++) {
        for (uint32_t i = 0; i < n; i++) {
            IrOp& o = ops[i];
            uint8_t op = o.op;
            if (op == IR_NOP || (o.flags & 0x30u) != 0) continue;

            // 1. Self-move / zero-add elimination
            if (op == IR_MOV_RR64 && o.r1 == o.r2) { o.op = IR_NOP; continue; }
            if ((op == IR_ADD_RI64 || op == IR_SUB_RI64 || op == IR_ADD_RI32 || op == IR_SUB_RI32) &&
                o.imm == 0ULL && o.r1 != RSP) {
                o.op = IR_NOP; continue;
            }

            // 2. Strength reduction: IMUL_RRI64 r, r, 2^k -> SHL_I64 r, k
            if (op == IR_IMUL_RRI64 && o.r1 == o.r2 && o.imm > 0ULL && (o.imm & (o.imm - 1ULL)) == 0ULL) {
                uint8_t sh = (uint8_t)__ffsll((long long)o.imm) - 1u;
                if (sh == 0u) o.op = IR_NOP;
                else if (sh < 63u) o = {IR_SHL_I64, o.r1, sh, o.flags, 0, 0};
                continue;
            }

            // 3. Redundant jump to immediate next non-NOP
            if (op == IR_JMP) {
                int nxt = next_non_nop(ops, n, i + 1u);
                if (nxt >= 0 && (uint32_t)nxt == (uint32_t)o.imm) {
                    o.op = IR_NOP; continue;
                }
            }

            // 4. Redundant MOVSXD_RR r, r after MOVSXD_RR/RM r, any
            if ((op == IR_MOVSXD_RR || op == IR_MOVSXD_RM) && i + 1u < n) {
                int j = next_non_nop(ops, n, i + 1u);
                if (j >= 0 && !(ops[j].flags & 1u) &&
                    ops[j].op == IR_MOVSXD_RR && ops[j].r1 == o.r1 && ops[j].r2 == o.r1) {
                    ops[j].op = IR_NOP;
                }
            }

            // 5. Copy-fold into binary ALU: MOV_RR64 RCX, treg; ALU(RAX, RCX) -> ALU(RAX, treg)
            if (op == IR_MOV_RR64 && o.r1 == RCX && o.r2 != RAX && o.r2 != RCX) {
                int j = next_non_nop(ops, n, i + 1u);
                if (j >= 0 && !(ops[j].flags & 1u)) {
                    uint8_t aop = ops[j].op;
                    bool can_fold_r2 = (aop == IR_ADD_RR64 || aop == IR_ADD_RR32 ||
                                        aop == IR_IMUL_RR64 || aop == IR_IMUL_RR32 ||
                                        aop == IR_AND_RR64 || aop == IR_AND_RR32 ||
                                        aop == IR_OR_RR64 || aop == IR_OR_RR32 ||
                                        aop == IR_XOR_RR64 || aop == IR_XOR_RR32) &&
                                       ops[j].r1 == RAX && ops[j].r2 == RCX;
                    if (can_fold_r2 && is_reg_dead_at(ops, n, (uint32_t)j + 1u, RCX)) {
                        ops[j].r2 = o.r2;
                        o.op = IR_NOP;
                        continue;
                    }
                }
            }

            // 6. Store-copy-fold: MOV_RR64/MOVSXD_RR RAX, p; MOV_RR64 dst, RAX -> MOV dst, p
            if ((op == IR_MOV_RR64 || op == IR_MOVSXD_RR) && o.r1 == RAX && is_prom_or_leaf_reg(o.r2, leaf_prom_mask)) {
                int j = next_non_nop(ops, n, i + 1u);
                if (j >= 0 && !(ops[j].flags & 1u) &&
                    ops[j].op == IR_MOV_RR64 && ops[j].r2 == RAX && ops[j].r1 != RAX &&
                    is_reg_dead_at(ops, n, (uint32_t)j + 1u, RAX)) {
                    uint8_t dst = ops[j].r1;
                    ops[j].op = IR_NOP;
                    o = {op, dst, o.r2, o.flags, 0, 0};
                    continue;
                }
            }

            // 7B. Promoted-register compare fusion
            if ((op == IR_MOVSXD_RR || op == IR_MOV_RR64 || op == IR_MOV_RR32) &&
                o.r1 == RCX && is_prom_or_leaf_reg(o.r2, leaf_prom_mask)) {
                int j1 = next_non_nop(ops, n, i + 1u);
                int j2 = (j1 >= 0) ? next_non_nop(ops, n, (uint32_t)j1 + 1u) : -1;
                int j3 = (j2 >= 0) ? next_non_nop(ops, n, (uint32_t)j2 + 1u) : -1;
                if (j1 >= 0 && j2 >= 0 && j3 >= 0 &&
                    !(ops[j1].flags & 1u) && !(ops[j2].flags & 1u) && !(ops[j3].flags & 1u) &&
                    (ops[j1].op == IR_MOVSXD_RR || ops[j1].op == IR_MOV_RR64 || ops[j1].op == IR_MOV_RR32) &&
                    ops[j1].r1 == RAX && is_prom_or_leaf_reg(ops[j1].r2, leaf_prom_mask) &&
                    (ops[j2].op == IR_CMP_RR32 || ops[j2].op == IR_CMP_RR64) &&
                    ops[j2].r1 == RCX && ops[j2].r2 == RAX &&
                    ops[j3].op == IR_JCC) {
                    uint8_t p1 = o.r2;
                    uint8_t p2 = ops[j1].r2;
                    uint8_t keep_fl = o.flags;
                    o.op = IR_NOP;
                    ops[j1].op = IR_NOP;
                    ops[j2].r1 = p1;
                    ops[j2].r2 = p2;
                    ops[j2].flags |= (keep_fl & 1u);
                    continue;
                }
            }

            // 8. Dead Post-Increment Fusion (`i++` / `i--`)
            if ((op == IR_MOVSXD_RR || op == IR_MOV_RR64) && o.r1 == RAX && is_prom_or_leaf_reg(o.r2, leaf_prom_mask)) {
                uint8_t p = o.r2;
                bool is_32 = (op == IR_MOVSXD_RR);
                int j1 = next_non_nop(ops, n, i + 1u);
                int j2 = (j1 >= 0) ? next_non_nop(ops, n, (uint32_t)j1 + 1u) : -1;
                if (j1 >= 0 && j2 >= 0 && !(ops[j1].flags & 1u) && !(ops[j2].flags & 1u) &&
                    ops[j1].op == IR_MOV_RR64 && ops[j1].r1 == R11 && ops[j1].r2 == RAX &&
                    (ops[j2].op == IR_ADD_RI64 || ops[j2].op == IR_SUB_RI64) && ops[j2].r1 == RAX) {
                    int j3 = next_non_nop(ops, n, (uint32_t)j2 + 1u);
                    int j_sext = -1;
                    if (j3 >= 0 && !(ops[j3].flags & 1u) &&
                        ops[j3].op == IR_MOVSXD_RR && ops[j3].r1 == RAX && ops[j3].r2 == RAX) {
                        j_sext = j3;
                        j3 = next_non_nop(ops, n, (uint32_t)j3 + 1u);
                    }
                    int j4 = (j3 >= 0) ? next_non_nop(ops, n, (uint32_t)j3 + 1u) : -1;
                    if (j3 >= 0 && j4 >= 0 && !(ops[j3].flags & 1u) && !(ops[j4].flags & 1u) &&
                        (ops[j3].op == IR_MOVSXD_RR || ops[j3].op == IR_MOV_RR64) &&
                        ops[j3].r1 == p && ops[j3].r2 == RAX &&
                        ops[j4].op == IR_MOV_RR64 && ops[j4].r1 == RAX && ops[j4].r2 == R11 &&
                        is_reg_dead_at(ops, n, (uint32_t)j4 + 1u, RAX)) {
                        uint8_t new_op = (ops[j2].op == IR_ADD_RI64)
                                         ? (is_32 ? IR_ADD_RI32 : IR_ADD_RI64)
                                         : (is_32 ? IR_SUB_RI32 : IR_SUB_RI64);
                        uint64_t imm = ops[j2].imm;
                        uint8_t keep_flags = o.flags;
                        o = {new_op, p, 0, keep_flags, 0, imm};
                        ops[j1].op = IR_NOP;
                        ops[j2].op = IR_NOP;
                        if (j_sext >= 0) ops[j_sext].op = IR_NOP;
                        ops[j3].op = IR_NOP;
                        ops[j4].op = IR_NOP;
                        continue;
                    }
                }
            }

            // 9 (-O2+): Direct Accumulator Fusion:
            //   MOV_RR64/MOVSXD treg, p_acc; ...; [optional MOV RCX, treg]; ADD_RR RAX, treg/RCX; MOV p_acc, RAX
            //   --> NOP; ...; ADD_RR p_acc, RAX; NOP
            if (opt_level >= 2u && (op == IR_MOV_RR64 || op == IR_MOVSXD_RR) &&
                is_prom_or_leaf_reg(o.r2, leaf_prom_mask) &&
                (o.r1 == R8 || o.r1 == R9 || o.r1 == R10 || o.r1 == RDI || o.r1 == RSI || o.r1 == RDX)) {
                uint8_t treg = o.r1;
                uint8_t pacc = o.r2;
                bool ok = true;
                int use_idx = -1;
                for (uint32_t k = i + 1u; k < n && k < i + 64u; k++) {
                    if (ops[k].op == IR_NOP) continue;
                    if ((ops[k].flags & 1u) || is_barrier_or_cf(ops[k].op)) { ok = false; break; }
                    if (op_written_gprs(ops[k]) & (1u << pacc)) { ok = false; break; }
                    if (op_touched_gprs(ops[k]) & (1u << treg)) {
                        use_idx = (int)k;
                        break;
                    }
                }
                if (ok && use_idx >= 0) {
                    int mov_rcx_idx = -1;
                    int alu_idx = use_idx;
                    uint8_t expect_r2 = treg;
                    if (ops[use_idx].op == IR_MOV_RR64 && ops[use_idx].r1 == RCX && ops[use_idx].r2 == treg) {
                        mov_rcx_idx = use_idx;
                        alu_idx = next_non_nop(ops, n, (uint32_t)use_idx + 1u);
                        expect_r2 = RCX;
                    }
                    if (alu_idx >= 0 && !(ops[alu_idx].flags & 1u)) {
                        uint8_t uop = ops[alu_idx].op;
                        if ((uop == IR_ADD_RR64 || uop == IR_ADD_RR32 || uop == IR_XOR_RR64 || uop == IR_XOR_RR32 ||
                             uop == IR_OR_RR64 || uop == IR_OR_RR32) &&
                            ops[alu_idx].r1 == RAX && ops[alu_idx].r2 == expect_r2) {
                            int j_st = next_non_nop(ops, n, (uint32_t)alu_idx + 1u);
                            int j_sext = -1;
                            if (j_st >= 0 && !(ops[j_st].flags & 1u) &&
                                ops[j_st].op == IR_MOVSXD_RR && ops[j_st].r1 == RAX && ops[j_st].r2 == RAX) {
                                j_sext = j_st;
                                j_st = next_non_nop(ops, n, (uint32_t)j_st + 1u);
                            }
                            if (j_st >= 0 && !(ops[j_st].flags & 1u) &&
                                ((uop == IR_ADD_RR64 || uop == IR_XOR_RR64 || uop == IR_OR_RR64)
                                 ? (ops[j_st].op == IR_MOV_RR64 && ops[j_st].r1 == pacc && ops[j_st].r2 == RAX)
                                 : ((ops[j_st].op == IR_MOVSXD_RR || ops[j_st].op == IR_MOV_RR32) && ops[j_st].r1 == pacc && ops[j_st].r2 == RAX)) &&
                                is_reg_dead_at(ops, n, (uint32_t)j_st + 1u, RAX)) {
                                o.op = IR_NOP;
                                if (mov_rcx_idx >= 0) ops[mov_rcx_idx].op = IR_NOP;
                                ops[alu_idx].r1 = pacc;
                                ops[alu_idx].r2 = RAX;
                                if (j_sext >= 0) ops[j_sext].op = IR_NOP;
                                ops[j_st].op = IR_NOP;
                                continue;
                            }
                        }
                    }
                }
            }
        }
    }

    // ========================================================
    // STAGE 3 (-O3): Canonical Counted-Loop 4x Unrolling!
    // Detects inner loop:
    //   L_head: CMP_RR32 p_i, p_n
    //           JCC(CC_GE) L_exit
    //           <body (no CF, no CALL, <=40 non-NOP ops, p_i & p_n unmodified, R11 untouched)>
    //           ADD_RI32 p_i, 1
    //           JMP L_head
    // Rewrites into: 4x unrolled fast loop (i+3 < n) + scalar tail loop!
    // ========================================================
    if (opt_level >= 3u && n <= 512u) {
        // Find a canonical inner loop to unroll (up to 1 innermost loop per function in prototype)
        int unroll_head = -1, unroll_jcc = -1, unroll_inc = -1, unroll_jmp = -1;
        uint32_t unroll_exit = 0u;
        uint8_t p_i = 0, p_n = 0;
        uint32_t body_count = 0u;

        for (uint32_t i = 0; i < n; i++) {
            if (ops[i].op != IR_JMP) continue;
            uint32_t head = (uint32_t)ops[i].imm;
            if (head >= i) continue; // not a back-edge
            // Find first non-NOP at head
            int h0 = next_non_nop(ops, n, head);
            if (h0 < 0 || (uint32_t)h0 >= i) continue;
            if (ops[h0].op != IR_CMP_RR32) continue;
            int h1 = next_non_nop(ops, n, (uint32_t)h0 + 1u);
            if (h1 < 0 || (uint32_t)h1 >= i) continue;
            if (ops[h1].op != IR_JCC || ops[h1].r1 != CC_GE) continue;
            uint32_t exit_tgt = (uint32_t)ops[h1].imm;
            if (exit_tgt <= i || exit_tgt >= n) continue;

            // Find latch increment right before JMP i
            int inc = -1;
            for (int k = (int)i - 1; k > h1; k--) {
                if (ops[k].op != IR_NOP) { inc = k; break; }
            }
            if (inc < 0) continue;
            uint8_t cand_i = ops[h0].r1;
            uint8_t cand_n = ops[h0].r2;
            if (cand_i == cand_n || cand_i == R11 || cand_n == R11) continue;
            if (!is_prom_or_leaf_reg(cand_i, leaf_prom_mask) || !is_prom_or_leaf_reg(cand_n, leaf_prom_mask)) continue;
            if (ops[inc].op != IR_ADD_RI32 || ops[inc].r1 != cand_i || ops[inc].imm != 1ULL) continue;

            // Verify body (h1+1 .. inc-1) has no CF/CALL/branch targets, <= 40 non-NOP ops,
            // doesn't write cand_i or cand_n, and doesn't touch R11!
            bool body_ok = true;
            uint32_t bcnt = 0u;
            uint16_t b_written = 0u;
            uint16_t b_touched = 0u;
            for (uint32_t k = (uint32_t)h1 + 1u; k < (uint32_t)inc; k++) {
                if (ops[k].op == IR_NOP) continue;
                if ((ops[k].flags & 1u) || is_barrier_or_cf(ops[k].op)) { body_ok = false; break; }
                b_written |= op_written_gprs(ops[k]);
                b_touched |= op_touched_gprs(ops[k]);
                bcnt++;
            }
            if (!body_ok || bcnt == 0u || bcnt > 40u) continue;
            if (b_written & ((1u << cand_i) | (1u << cand_n))) continue;
            if (b_touched & (1u << R11)) continue;

            unroll_head = (int)head;
            unroll_jcc  = h1;
            unroll_inc  = inc;
            unroll_jmp  = (int)i;
            unroll_exit = exit_tgt;
            p_i = cand_i;
            p_n = cand_n;
            body_count = bcnt;
            break;
        }

        if (unroll_head >= 0) {
            // Extra ops added: 4 header ops + 4 * (body_count + 1) + 1 jmp = 5 + 4*(body_count+1)
            uint32_t extra = 6u + 4u * (body_count + 1u);
            uint32_t new_n = n + extra;
            uint32_t new_off = atomicAdd(d_ir_bump, new_n);
            if (new_off + new_n <= ir_arena_cap) {
                IrOp* nops = d_ir_arena + new_off;
                uint16_t old_to_new[512];
                uint32_t w = 0u;

                // Copy ops [0 .. unroll_head - 1]
                for (uint32_t k = 0; k < (uint32_t)unroll_head; k++) {
                    old_to_new[k] = (uint16_t)w;
                    nops[w++] = ops[k];
                }

                // Emit 4x Unrolled Fast Loop at L_fast!
                uint32_t l_fast = w;
                old_to_new[unroll_head] = (uint16_t)l_fast; // outer entry jumps to L_fast!
                // Fast guard: R11 = p_i; R11 += 3; CMP_RR32 R11, p_n; JGE L_scalar
                nops[w++] = {IR_MOV_RR32, R11, p_i, 1u, 0, 0};
                nops[w++] = {IR_ADD_RI32, R11, 0, 0, 0, 3ULL};
                nops[w++] = {IR_CMP_RR32, R11, p_n, 0, 0, 0};
                uint32_t fast_jge_idx = w;
                nops[w++] = {IR_JCC, CC_GE, 0, 0, 0, 0}; // patched to l_scalar

                // Emit 4x unrolled body + p_i += 1
                for (int u = 0; u < 4; u++) {
                    for (uint32_t k = (uint32_t)unroll_jcc + 1u; k < (uint32_t)unroll_inc; k++) {
                        if (ops[k].op != IR_NOP) {
                            IrOp cp = ops[k];
                            cp.flags &= ~1u;
                            nops[w++] = cp;
                        }
                    }
                    nops[w++] = {IR_ADD_RI32, p_i, 0, 0, 0, 1ULL};
                }
                nops[w++] = {IR_JMP, 0, 0, 0, 0, (uint64_t)l_fast};

                // Emit original scalar tail loop at L_scalar!
                uint32_t l_scalar = w;
                nops[fast_jge_idx].imm = (uint64_t)l_scalar;
                for (uint32_t k = (uint32_t)unroll_head; k < n; k++) {
                    if (k > (uint32_t)unroll_head) old_to_new[k] = (uint16_t)w;
                    IrOp cp = ops[k];
                    if (k == (uint32_t)unroll_head) cp.flags |= 1u;
                    nops[w++] = cp;
                }

                // Remap ALL branch targets in nops[0..w-1]
                // Note: the scalar loop's own back-edge at old unroll_jmp must jump to l_scalar!
                uint32_t scalar_jmp_new = old_to_new[unroll_jmp];
                for (uint32_t k = 0; k < w; k++) {
                    if (k == fast_jge_idx || k == l_scalar - 1u) continue; // already exact new idx
                    if (k == scalar_jmp_new) {
                        nops[k].imm = (uint64_t)l_scalar;
                        continue;
                    }
                    uint8_t op = nops[k].op;
                    if ((op == IR_JMP || op == IR_JCC) && nops[k].imm < n) {
                        uint32_t old_t = (uint32_t)nops[k].imm;
                        nops[k].imm = (uint64_t)old_to_new[old_t];
                    }
                }
                (void)unroll_exit;

                fm.ir_off = new_off;
                fm.ir_len = w;
            }
        }
    }
}

__global__ void k_arch_d_opt_o3(
    const FuncJob* __restrict__ d_jobs,
    const uint32_t* __restrict__ d_sorted_job_idx,
    uint32_t num_jobs,
    IrOp* __restrict__ d_ir_arena,
    IrFuncMeta* __restrict__ d_meta,
    uint32_t* __restrict__ d_ir_bump,
    uint32_t ir_arena_cap,
    uint32_t opt_level)
{
    uint32_t idx = blockIdx.x * blockDim.x + threadIdx.x;
    uint32_t stride = gridDim.x * blockDim.x;
    for (uint32_t slot = idx; slot < num_jobs; slot += stride) {
        uint32_t jid = d_sorted_job_idx ? d_sorted_job_idx[slot] : slot;
        opt_o3_single_func(jid, d_ir_arena, d_meta, d_ir_bump, ir_arena_cap, opt_level);
    }
}

void gpu_launch_opt_o3(
    uint32_t warp_blocks,
    const FuncJob* d_jobs,
    const uint32_t* d_sorted_job_idx,
    uint32_t num_jobs,
    IrOp* d_ir_arena,
    IrFuncMeta* d_meta,
    uint32_t* d_ir_bump,
    uint32_t ir_arena_cap,
    uint32_t compile_flags)
{
    uint32_t opt_level = (compile_flags & CF_OPT_MASK) >> CF_OPT_SHIFT;
    if (opt_level == 0u || num_jobs == 0u) return;
    uint32_t blocks = (num_jobs + 127u) / 128u;
    if (blocks > warp_blocks) blocks = warp_blocks;
    if (blocks == 0u) blocks = 1u;
    k_arch_d_opt_o3<<<blocks, 128>>>(
        d_jobs, d_sorted_job_idx, num_jobs, d_ir_arena, d_meta,
        d_ir_bump, ir_arena_cap, opt_level);
}
