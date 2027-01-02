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

__device__ __forceinline__ void remap_ir_op_gprs(IrOp& o, const uint8_t rmap[16]) {
    uint8_t op = o.op;
    if (op == IR_NOP || op == IR_JMP || op == IR_JCC || op == IR_UD2 ||
        op == IR_CLABEL || op == IR_ASM_BARRIER ||
        op == IR_CALL_SYM || op == IR_CALL_R64 || op == IR_RET || op == IR_LEAVE ||
        op == IR_INLINE_ASM || op == IR_RAW_BYTES ||
        op == IR_REP_MOVSB || op == IR_REP_STOSB || op == IR_CQO || op == IR_CDQ ||
        op == IR_MOVSD_RR || op == IR_MOVSS_RR || op == IR_ADDSD || op == IR_SUBSD ||
        op == IR_MULSD || op == IR_DIVSD || op == IR_ADDSS || op == IR_SUBSS ||
        op == IR_MULSS || op == IR_DIVSS || op == IR_UCOMISD || op == IR_UCOMISS ||
        op == IR_PXOR_XX || op == IR_CVTSS2SD || op == IR_CVTSD2SS ||
        op == IR_VZERO || op == IR_VADD_I8 || op == IR_VSUB_I8 ||
        op == IR_VADD_I32 || op == IR_VSUB_I32 || op == IR_VMUL_I32 ||
        op == IR_VAND_128 || op == IR_VOR_128 || op == IR_VXOR_128 ||
        op == IR_VADD_F32 || op == IR_VSUB_F32 || op == IR_VMUL_F32 ||
        op == IR_VADD_F64 || op == IR_VSUB_F64 || op == IR_VMUL_F64)
        return;
    if (op == IR_SETCC ||
        op == IR_MOVSD_XM || op == IR_MOVSS_XM || op == IR_MOVQ_XR || op == IR_MOVD_XR ||
        op == IR_CVTSI2SD64 || op == IR_CVTSI2SS64 || op == IR_VLD128 || op == IR_VDUP8 || op == IR_VDUP32) {
        o.r2 = rmap[o.r2 & 15u];
        return;
    }
    if (op == IR_IDIV64 || op == IR_DIV64 || op == IR_MUL64 || op == IR_IDIV32 || op == IR_DIV32 ||
        op == IR_SHL_CL64 || op == IR_SHR_CL64 || op == IR_SAR_CL64 ||
        op == IR_SHL_CL32 || op == IR_SHR_CL32 || op == IR_SAR_CL32 ||
        op == IR_MOVSD_MX || op == IR_MOVSS_MX || op == IR_MOVQ_RX || op == IR_MOVD_RX ||
        op == IR_CVTTSD2SI64 || op == IR_CVTTSS2SI64 || op == IR_VST128 || op == IR_VHADD_I32 ||
        op == IR_PUSH || op == IR_POP || op == IR_PROLOGUE_SUB_RSP ||
        op == IR_MOV_RI64 || op == IR_MOV_RI32 ||
        op == IR_LEA_RIP_RELOC || op == IR_MOV_RIP_GOT || op == IR_MOV_SYM_32S ||
        op == IR_ADD_RI64 || op == IR_OR_RI64 || op == IR_AND_RI64 || op == IR_SUB_RI64 ||
        op == IR_XOR_RI64 || op == IR_CMP_RI64 ||
        op == IR_ADD_RI32 || op == IR_OR_RI32 || op == IR_AND_RI32 || op == IR_SUB_RI32 ||
        op == IR_XOR_RI32 || op == IR_CMP_RI32 ||
        op == IR_NEG64 || op == IR_NOT64 || op == IR_NEG32 || op == IR_NOT32 ||
        op == IR_SHL_I64 || op == IR_SHR_I64 || op == IR_SAR_I64 ||
        op == IR_BSWAP32 || op == IR_BSWAP64) {
        o.r1 = rmap[o.r1 & 15u];
        return;
    }
    o.r1 = rmap[o.r1 & 15u];
    o.r2 = rmap[o.r2 & 15u];
}

__device__ __forceinline__ bool is_sw_jt_op(uint8_t op) {
    return op == IR_SW_JUMPTABLE || op == IR_SW_JT_DEFAULT || op == IR_SW_JT_ENTRY;
}

__device__ __forceinline__ bool is_branch_target_op(uint8_t op) {
    return op == IR_JMP || op == IR_JCC || op == IR_SW_JT_DEFAULT || op == IR_SW_JT_ENTRY;
}

__device__ __forceinline__ bool is_barrier_or_cf(uint8_t op) {
    return op == IR_JMP || op == IR_JCC || is_sw_jt_op(op) ||
           op == IR_CALL_SYM || op == IR_CALL_R64 ||
           op == IR_RET || op == IR_LEAVE || op == IR_PROLOGUE_SUB_RSP ||
           op == IR_ASM_BARRIER || op == IR_INLINE_ASM || op == IR_CLABEL ||
           op == IR_RAW_BYTES || op == IR_UD2;
}

__device__ __forceinline__ uint16_t op_touched_gprs(const IrOp& o) {
    uint8_t op = o.op;
    if (op == IR_NOP || op == IR_JMP || op == IR_JCC || op == IR_SW_JT_DEFAULT || op == IR_SW_JT_ENTRY ||
        op == IR_UD2 || op == IR_CLABEL || op == IR_ASM_BARRIER) return 0u;
    if (op == IR_SW_JUMPTABLE) return (1u << (o.r1 & 15u)) | (1u << RCX) | (1u << RDX);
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
        op == IR_PXOR_XX || op == IR_CVTSS2SD || op == IR_CVTSD2SS ||
        op == IR_VZERO || op == IR_VADD_I8 || op == IR_VSUB_I8 ||
        op == IR_VADD_I32 || op == IR_VSUB_I32 || op == IR_VMUL_I32 ||
        op == IR_VAND_128 || op == IR_VOR_128 || op == IR_VXOR_128 ||
        op == IR_VADD_F32 || op == IR_VSUB_F32 || op == IR_VMUL_F32 ||
        op == IR_VADD_F64 || op == IR_VSUB_F64 || op == IR_VMUL_F64)
        return 0u;
    if (op == IR_MOVSD_XM || op == IR_MOVSS_XM || op == IR_MOVQ_XR || op == IR_MOVD_XR ||
        op == IR_CVTSI2SD64 || op == IR_CVTSI2SS64 || op == IR_VLD128 || op == IR_VDUP8 || op == IR_VDUP32)
        return (1u << (o.r2 & 15u));
    if (op == IR_MOVSD_MX || op == IR_MOVSS_MX || op == IR_MOVQ_RX || op == IR_MOVD_RX ||
        op == IR_CVTTSD2SI64 || op == IR_CVTTSS2SI64 || op == IR_VST128 || op == IR_VHADD_I32)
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
    if (op == IR_SW_JUMPTABLE) return (1u << RCX) | (1u << RDX);
    if (op == IR_NOP || op == IR_JMP || op == IR_JCC || op == IR_SW_JT_DEFAULT || op == IR_SW_JT_ENTRY || op == IR_UD2 ||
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
        op == IR_CVTSI2SD64 || op == IR_CVTSI2SS64 ||
        op == IR_VLD128 || op == IR_VST128 || op == IR_VDUP8 || op == IR_VDUP32 || op == IR_VZERO ||
        op == IR_VADD_I8 || op == IR_VSUB_I8 ||
        op == IR_VADD_I32 || op == IR_VSUB_I32 || op == IR_VMUL_I32 ||
        op == IR_VAND_128 || op == IR_VOR_128 || op == IR_VXOR_128 ||
        op == IR_VADD_F32 || op == IR_VSUB_F32 || op == IR_VMUL_F32 ||
        op == IR_VADD_F64 || op == IR_VSUB_F64 || op == IR_VMUL_F64) return 0u;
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

__device__ __forceinline__ bool is_reg_dead_linear(const IrOp* ops, uint32_t n, uint32_t start_idx, uint8_t reg) {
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
        if (op == IR_JCC) {
            if (o.imm < n) {
                return is_reg_dead_linear(ops, n, cur + 1u, reg) &&
                       is_reg_dead_linear(ops, n, (uint32_t)o.imm, reg);
            }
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
    uint32_t opt_level,
    uint32_t* __restrict__ d_o2n)
{
    IrFuncMeta& fm = d_meta[jid];
    uint32_t n = fm.ir_len;
    if (n < 4u || n > 65536u) return;
    IrOp* ops = d_ir_arena + fm.ir_off;

    bool has_call = false;
    bool has_rep  = false;
    uint16_t func_touched_gprs = 0u;
    for (uint32_t i = 0; i < n; i++) {
        uint8_t op = ops[i].op;
        if (op == IR_INLINE_ASM || op == IR_RAW_BYTES) return;
        if (op == IR_CALL_SYM || op == IR_CALL_R64) has_call = true;
        if (op == IR_REP_MOVSB || op == IR_REP_STOSB) has_rep = true;
        func_touched_gprs |= op_touched_gprs(ops[i]);
    }

    // Rebuild branch target bit (flags & 1u) accurately
    for (uint32_t i = 0; i < n; i++) ops[i].flags &= ~1u;
    for (uint32_t i = 0; i < n; i++) {
        uint8_t op = ops[i].op;
        if (is_branch_target_op(op) && ops[i].imm < n) {
            ops[(uint32_t)ops[i].imm].flags |= 1u;
        }
    }

    // ========================================================
    // STAGE 2A (-O2+): Leaf-Function Extra Register Allocation!
    // ========================================================
    uint16_t leaf_prom_mask = 0u;
    if (opt_level >= 2u && !has_call && !has_rep) {
        uint8_t avail_regs[7];
        int navail = 0;
        static const uint8_t LEAF_CANDS[7] = { R10, R9, R8, R11, RSI, RDX, RDI };
        for (int c = 0; c < 7; c++) {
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
                int32_t lprom_disp[7];
                uint8_t lprom_kind[7];
                uint8_t lprom_reg[7];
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
    static const uint8_t SCRATCH_POOL[7] = { R10, R11, R8, R9, RDI, RSI, RDX };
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
            bool has_rsp_peek = false;
            for (uint32_t k = p_idx + 1u; k < i; k++) {
                if ((ops[k].flags & 1u) || is_barrier_or_cf(ops[k].op)) { span_ok = false; break; }
                if (ops[k].op == IR_MOV_RM64 && (ops[k].r2 & 15u) == RSP &&
                    ops[k].imm == 0ULL && (ops[k].r1 & 15u) != RSP) {
                    has_rsp_peek = true;
                    used_mask |= (uint16_t)(1u << (ops[k].r1 & 15u));
                    continue;
                }
                uint16_t tm = op_touched_gprs(ops[k]);
                if (tm & (1u << RSP)) { span_ok = false; break; }
                used_mask |= tm;
            }
            if (span_ok) {
                uint8_t chosen = 255u;
                for (int s = 0; s < 7; s++) {
                    uint8_t cand = SCRATCH_POOL[s];
                    if ((used_mask & (1u << cand)) != 0u) continue;
                    // Verify `cand` is not live after `i` (e.g. forwarded arg reg from cleanup pass)
                    bool live_after = false;
                    if (func_touched_gprs & (1u << cand)) {
                        for (uint32_t k = i + 1u; k < n; k++) {
                            const IrOp& ko = ops[k];
                            uint8_t kop = ko.op;
                            if (kop == IR_NOP) continue;
                            if (kop == IR_RET || kop == IR_LEAVE) {
                                if (cand == RDX) live_after = true;
                                break;
                            }
                            if (kop == IR_JMP || kop == IR_JCC) {
                                // Non-promoted caller-saved regs (except RDX for 128b struct return) are dead across branches
                                if (cand == RDX) live_after = true;
                                break;
                            }
                            if (kop == IR_CALL_SYM) {
                                if (cand != R10 && cand != R11) live_after = true;
                                break;
                            }
                            if (kop == IR_CALL_R64) {
                                if (cand != R11) live_after = true;
                                break;
                            }
                            if (is_barrier_or_cf(kop) || kop == IR_INLINE_ASM || kop == IR_RAW_BYTES) {
                                live_after = true;
                                break;
                            }
                            bool pure_redef =
                                ((kop == IR_MOV_RI64 || kop == IR_MOV_RI32 ||
                                  kop == IR_LEA_RIP_RELOC || kop == IR_MOV_RIP_GOT || kop == IR_MOV_SYM_32S) &&
                                 (ko.r1 & 15u) == cand) ||
                                ((kop == IR_MOV_RR64 || kop == IR_MOV_RR32 ||
                                  kop == IR_MOV_RM64 || kop == IR_MOV_RM32 ||
                                  kop == IR_MOVZX_RM8 || kop == IR_MOVZX_RM16 ||
                                  kop == IR_MOVSX_RM8 || kop == IR_MOVSX_RM16 || kop == IR_MOVSXD_RM ||
                                  kop == IR_LEA) &&
                                 (ko.r1 & 15u) == cand && (ko.r2 & 15u) != cand);
                            if (pure_redef) break;
                            if (op_touched_gprs(ko) & (1u << cand)) {
                                live_after = true;
                                break;
                            }
                        }
                    }
                    if (!live_after) {
                        chosen = cand;
                        break;
                    }
                }
                if (chosen != 255u) {
                    ops[p_idx] = {IR_MOV_RR64, chosen, RAX, ops[p_idx].flags, 0, 0};
                    if (has_rsp_peek) {
                        for (uint32_t k = p_idx + 1u; k < i; k++) {
                            if (ops[k].op == IR_MOV_RM64 && (ops[k].r2 & 15u) == RSP &&
                                ops[k].imm == 0ULL && (ops[k].r1 & 15u) != RSP) {
                                ops[k] = {IR_MOV_RR64, ops[k].r1, chosen, ops[k].flags, 0, 0};
                            }
                        }
                    }
                    ops[i]     = {IR_MOV_RR64, pop_dst, chosen, ops[i].flags, 0, 0};
                }
            }
        } else if (op == IR_PUSH || op == IR_POP) {
            stk_depth = 0;
        }
    }

    // ========================================================
    // STAGE 1B/2B (-O1+ / -O2+): Multi-Pass Peephole, Strength Reduction,
    // Address-Mode Folding, Generalized Copy-Prop & Accumulator Fusion!
    // ========================================================
    auto next_uses_flags = [&](uint32_t start) -> bool {
        for (uint32_t k = start; k < n && k < start + 16u; k++) {
            uint8_t kop = ops[k].op;
            if (kop == IR_NOP) continue;
            if (kop == IR_JCC || kop == IR_SETCC || kop == IR_INLINE_ASM ||
                kop == IR_RAW_BYTES || kop == IR_ASM_BARRIER) return true;
            if (kop == IR_JMP || kop == IR_RET || kop == IR_LEAVE ||
                kop == IR_CALL_SYM || kop == IR_CALL_R64 ||
                kop == IR_CMP_RR64 || kop == IR_CMP_RR32 || kop == IR_CMP_RI64 || kop == IR_CMP_RI32 ||
                kop == IR_TEST_RR64 || kop == IR_TEST_RR32 || kop == IR_UCOMISD || kop == IR_UCOMISS ||
                kop == IR_ADD_RR64 || kop == IR_SUB_RR64 || kop == IR_ADD_RR32 || kop == IR_SUB_RR32 ||
                kop == IR_ADD_RI64 || kop == IR_SUB_RI64 || kop == IR_ADD_RI32 || kop == IR_SUB_RI32 ||
                kop == IR_AND_RR64 || kop == IR_OR_RR64 || kop == IR_XOR_RR64 ||
                kop == IR_AND_RR32 || kop == IR_OR_RR32 || kop == IR_XOR_RR32)
                return false;
            if (kop == IR_MOV_RR64 || kop == IR_MOV_RR32 || kop == IR_MOV_RM64 || kop == IR_MOV_RM32 ||
                kop == IR_MOVSXD_RM || kop == IR_MOVZX_RM8 || kop == IR_MOVSX_RM8 ||
                kop == IR_MOVZX_RM16 || kop == IR_MOVSX_RM16 ||
                kop == IR_MOV_MR64 || kop == IR_MOV_MR32 || kop == IR_MOV_MR16 || kop == IR_MOV_MR8 ||
                kop == IR_MOVSD_XM || kop == IR_MOVSS_XM || kop == IR_MOVSD_MX || kop == IR_MOVSS_MX ||
                kop == IR_MOVSXD_RR || kop == IR_MOVZX_RR8 || kop == IR_MOVSX_RR8 ||
                kop == IR_MOVZX_RR16 || kop == IR_MOVSX_RR16 || kop == IR_LEA ||
                kop == IR_PUSH || kop == IR_POP)
                continue;
            return true;
        }
        return true;
    };
    auto is_mem_load = [](uint8_t op) -> bool {
        return op == IR_MOV_RM64 || op == IR_MOV_RM32 || op == IR_MOVSXD_RM ||
               op == IR_MOVZX_RM8 || op == IR_MOVSX_RM8 || op == IR_MOVZX_RM16 || op == IR_MOVSX_RM16 ||
               op == IR_MOVSD_XM || op == IR_MOVSS_XM;
    };
    auto is_mem_store = [](uint8_t op) -> bool {
        return op == IR_MOV_MR64 || op == IR_MOV_MR32 || op == IR_MOV_MR16 || op == IR_MOV_MR8 ||
               op == IR_MOVSD_MX || op == IR_MOVSS_MX;
    };
    auto is_zext32_def = [](const IrOp& x) -> bool {
        uint8_t op = x.op;
        if (op == IR_MOV_RI64) return (x.imm >> 32) == 0ULL;
        return op == IR_MOV_RI32 || op == IR_MOV_RR32 || op == IR_MOV_RM32 ||
               op == IR_MOVZX_RM8 || op == IR_MOVZX_RM16 || op == IR_MOVZX_RR8 || op == IR_MOVZX_RR16 ||
               op == IR_ADD_RR32 || op == IR_SUB_RR32 || op == IR_ADD_RI32 || op == IR_SUB_RI32 ||
               op == IR_AND_RR32 || op == IR_OR_RR32 || op == IR_XOR_RR32 ||
               op == IR_AND_RI32 || op == IR_OR_RI32 || op == IR_XOR_RI32 ||
               op == IR_IMUL_RR32 || op == IR_NEG32 || op == IR_NOT32 ||
               op == IR_SHL_CL32 || op == IR_SHR_CL32 || op == IR_SAR_CL32 ||
               op == IR_BSWAP32 || op == IR_BSR32 || op == IR_BSF32 || op == IR_POPCNT32 ||
               op == IR_VHADD_I32 || op == IR_SETCC;
    };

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

            // 1b. Redundant 32-bit self-move after a 32-bit zero-extending def
            if (is_zext32_def(o) && i + 1u < n) {
                uint8_t z_dst = (op == IR_SETCC) ? o.r2 : o.r1;
                int j = next_non_nop(ops, n, i + 1u);
                if (j >= 0 && !(ops[j].flags & 1u) && (ops[j].flags & 0x30u) == 0 &&
                    ops[j].op == IR_MOV_RR32 && ops[j].r1 == z_dst && ops[j].r2 == z_dst) {
                    ops[j].op = IR_NOP;
                }
            }

            // 1e (-O2+). Generalized CMP/TEST + SETCC + [MOVZX/MOV_RR32] + TEST/CMP0 + JCC -> Direct JCC!
            if (opt_level >= 2u &&
                (op == IR_CMP_RR64 || op == IR_CMP_RR32 || op == IR_CMP_RI64 || op == IR_CMP_RI32 ||
                 op == IR_TEST_RR64 || op == IR_TEST_RR32)) {
                int j1 = next_non_nop(ops, n, i + 1u);
                if (j1 >= 0 && !(ops[j1].flags & 1u) && (ops[j1].flags & 0x30u) == 0 &&
                    ops[j1].op == IR_SETCC) {
                    uint8_t cc = ops[j1].r1;
                    uint8_t sr = ops[j1].r2;
                    bool safe_cc = (cc == CC_E || cc == CC_NE || cc == CC_L || cc == CC_GE ||
                                    cc == CC_LE || cc == CC_G || cc == CC_B || cc == CC_AE ||
                                    cc == CC_BE || cc == CC_A);
                    if (safe_cc) {
                        int cur_j = next_non_nop(ops, n, (uint32_t)j1 + 1u);
                        int ext1 = -1, ext2 = -1;
                        if (cur_j >= 0 && !(ops[cur_j].flags & 1u) && (ops[cur_j].flags & 0x30u) == 0 &&
                            (ops[cur_j].op == IR_MOVZX_RR8 || ops[cur_j].op == IR_MOV_RR32) &&
                            ops[cur_j].r1 == sr && ops[cur_j].r2 == sr) {
                            ext1 = cur_j;
                            cur_j = next_non_nop(ops, n, (uint32_t)cur_j + 1u);
                        }
                        if (cur_j >= 0 && !(ops[cur_j].flags & 1u) && (ops[cur_j].flags & 0x30u) == 0 &&
                            ops[cur_j].op == IR_MOV_RR32 &&
                            ops[cur_j].r1 == sr && ops[cur_j].r2 == sr) {
                            ext2 = cur_j;
                            cur_j = next_non_nop(ops, n, (uint32_t)cur_j + 1u);
                        }
                        if (cur_j >= 0 && !(ops[cur_j].flags & 1u) && (ops[cur_j].flags & 0x30u) == 0) {
                            uint8_t top = ops[cur_j].op;
                            bool is_zero_test =
                                ((top == IR_TEST_RR64 || top == IR_TEST_RR32) && ops[cur_j].r1 == sr && ops[cur_j].r2 == sr) ||
                                ((top == IR_CMP_RI64 || top == IR_CMP_RI32) && ops[cur_j].r1 == sr && ops[cur_j].imm == 0ULL);
                            if (is_zero_test) {
                                int jj = next_non_nop(ops, n, (uint32_t)cur_j + 1u);
                                if (jj >= 0 && !(ops[jj].flags & 1u) && (ops[jj].flags & 0x30u) == 0 &&
                                    ops[jj].op == IR_JCC && (ops[jj].r1 == CC_E || ops[jj].r1 == CC_NE) &&
                                    ops[jj].imm < n &&
                                    is_reg_dead_linear(ops, n, (uint32_t)jj + 1u, sr) &&
                                    is_reg_dead_linear(ops, n, (uint32_t)ops[jj].imm, sr)) {
                                    uint8_t new_cc = (ops[jj].r1 == CC_E) ? (uint8_t)(cc ^ 1u) : cc;
                                    ops[j1].op = IR_NOP;
                                    if (ext1 >= 0) ops[ext1].op = IR_NOP;
                                    if (ext2 >= 0) ops[ext2].op = IR_NOP;
                                    ops[cur_j].op = IR_NOP;
                                    ops[jj].r1 = new_cc;
                                    continue;
                                }
                            }
                        }
                    }
                }
            }

            // 1c (-O2+). Address-Mode & Struct-Offset Folding:
            //   (a) Chained ADD_RI64 ptr, off1; ADD_RI64 ptr, off2 -> ADD_RI64 ptr, off1+off2
            //   (b) ADD_RI64 ptr, off; MOV_RM*/MR* [ptr + d] -> MOV_RM*/MR* [ptr + off + d]
            if (opt_level >= 2u && op == IR_ADD_RI64 && o.r1 != RSP && o.r1 != RBP) {
                int64_t off1 = (int64_t)(int32_t)o.imm;
                if ((int64_t)o.imm == off1 && !next_uses_flags(i + 1u)) {
                    int j = next_non_nop(ops, n, i + 1u);
                    if (j >= 0 && !(ops[j].flags & 1u) && (ops[j].flags & 0x30u) == 0) {
                        uint8_t jop = ops[j].op;
                        if (jop == IR_ADD_RI64 && ops[j].r1 == o.r1 && !next_uses_flags((uint32_t)j + 1u)) {
                            int64_t off2 = (int64_t)(int32_t)ops[j].imm;
                            int64_t sum = off1 + off2;
                            if ((int64_t)ops[j].imm == off2 && sum >= -0x7FFF0000LL && sum <= 0x7FFF0000LL) {
                                o.imm = (uint64_t)sum;
                                ops[j].op = IR_NOP;
                                continue;
                            }
                        } else if (is_mem_load(jop) && (ops[j].r2 & 15u) == o.r1) {
                            bool is_xmm = (jop == IR_MOVSD_XM || jop == IR_MOVSS_XM);
                            bool ptr_dead = (!is_xmm && (ops[j].r1 & 15u) == o.r1) ||
                                            is_reg_dead_at(ops, n, (uint32_t)j + 1u, o.r1);
                            int64_t sum = (int64_t)(int32_t)ops[j].imm + off1;
                            if (ptr_dead && sum >= -0x7FFF0000LL && sum <= 0x7FFF0000LL) {
                                ops[j].imm = (uint64_t)sum;
                                ops[j].flags |= (o.flags & 1u);
                                o.op = IR_NOP;
                                continue;
                            }
                        } else if (is_mem_store(jop) && (ops[j].r1 & 15u) == o.r1) {
                            bool is_xmm = (jop == IR_MOVSD_MX || jop == IR_MOVSS_MX);
                            bool val_is_ptr = (!is_xmm && (ops[j].r2 & 15u) == o.r1);
                            int64_t sum = (int64_t)(int32_t)ops[j].imm + off1;
                            if (!val_is_ptr && is_reg_dead_at(ops, n, (uint32_t)j + 1u, o.r1) &&
                                sum >= -0x7FFF0000LL && sum <= 0x7FFF0000LL) {
                                ops[j].imm = (uint64_t)sum;
                                ops[j].flags |= (o.flags & 1u);
                                o.op = IR_NOP;
                                continue;
                            }
                        }
                    }
                }
            }

            // 1d (-O2+). Base-Copy + Load/Store Folding:
            //   MOV_RR64 tmp, base; MOV_RM*/MR* [tmp + d] -> MOV_RM*/MR* [base + d]
            if (opt_level >= 2u && op == IR_MOV_RR64 && o.r1 != o.r2 && o.r2 != RSP && o.r2 != RBP) {
                int j = next_non_nop(ops, n, i + 1u);
                if (j >= 0 && !(ops[j].flags & 1u) && (ops[j].flags & 0x30u) == 0) {
                    uint8_t jop = ops[j].op;
                    if (is_mem_load(jop) && (ops[j].r2 & 15u) == o.r1) {
                        bool is_xmm = (jop == IR_MOVSD_XM || jop == IR_MOVSS_XM);
                        bool tmp_dead = (!is_xmm && (ops[j].r1 & 15u) == o.r1) ||
                                        is_reg_dead_at(ops, n, (uint32_t)j + 1u, o.r1);
                        if (tmp_dead) {
                            ops[j].r2 = o.r2;
                            ops[j].flags |= (o.flags & 1u);
                            o.op = IR_NOP;
                            continue;
                        }
                    } else if (is_mem_store(jop) && (ops[j].r1 & 15u) == o.r1) {
                        bool is_xmm = (jop == IR_MOVSD_MX || jop == IR_MOVSS_MX);
                        bool val_is_tmp = (!is_xmm && (ops[j].r2 & 15u) == o.r1);
                        if (!val_is_tmp && is_reg_dead_at(ops, n, (uint32_t)j + 1u, o.r1)) {
                            ops[j].r1 = o.r2;
                            ops[j].flags |= (o.flags & 1u);
                            o.op = IR_NOP;
                            continue;
                        }
                    }
                }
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

            // 5. Generalized Copy-fold into binary ALU / CMP / TEST:
            //    MOV_RR64/32 tmp, src; OP dst, tmp -> OP dst, src (when tmp dead after)
            if ((op == IR_MOV_RR64 || op == IR_MOV_RR32) && o.r1 != o.r2 && o.r2 != RSP && o.r2 != RBP) {
                int j = next_non_nop(ops, n, i + 1u);
                if (j >= 0 && !(ops[j].flags & 1u) && (ops[j].flags & 0x30u) == 0) {
                    uint8_t aop = ops[j].op;
                    bool is64_op = (aop == IR_ADD_RR64 || aop == IR_SUB_RR64 || aop == IR_IMUL_RR64 ||
                                    aop == IR_AND_RR64 || aop == IR_OR_RR64 || aop == IR_XOR_RR64 ||
                                    aop == IR_CMP_RR64 || aop == IR_TEST_RR64);
                    bool is32_op = (aop == IR_ADD_RR32 || aop == IR_SUB_RR32 || aop == IR_IMUL_RR32 ||
                                    aop == IR_AND_RR32 || aop == IR_OR_RR32 || aop == IR_XOR_RR32 ||
                                    aop == IR_CMP_RR32 || aop == IR_TEST_RR32);
                    bool match_w = (op == IR_MOV_RR64) ? (is64_op || is32_op) : is32_op;
                    if (match_w && ops[j].r2 == o.r1 && ops[j].r1 != o.r1 &&
                        is_reg_dead_at(ops, n, (uint32_t)j + 1u, o.r1)) {
                        ops[j].r2 = o.r2;
                        ops[j].flags |= (o.flags & 1u);
                        o.op = IR_NOP;
                        continue;
                    }
                    bool is_cmp = (aop == IR_CMP_RR64 || aop == IR_TEST_RR64 ||
                                   aop == IR_CMP_RR32 || aop == IR_TEST_RR32);
                    if (match_w && is_cmp && ops[j].r1 == o.r1 && ops[j].r2 != o.r1 &&
                        is_reg_dead_at(ops, n, (uint32_t)j + 1u, o.r1)) {
                        ops[j].r1 = o.r2;
                        ops[j].flags |= (o.flags & 1u);
                        o.op = IR_NOP;
                        continue;
                    }
                }
            }

            // 6. Generalized Pure-Producer -> MOV_RR64/32 Destination Folding:
            //    OP tmp, ...; MOV_RR64/32 dst, tmp -> OP dst, ... (when tmp dead after j)
            {
                bool is_pure_prod =
                    (op == IR_MOV_RI64 || op == IR_MOV_RI32 || op == IR_MOV_RR64 || op == IR_MOV_RR32 ||
                     op == IR_MOV_RM64 || op == IR_MOV_RM32 || op == IR_MOVSXD_RM ||
                     op == IR_MOVZX_RM8 || op == IR_MOVSX_RM8 || op == IR_MOVZX_RM16 || op == IR_MOVSX_RM16 ||
                     op == IR_MOVSXD_RR || op == IR_MOVZX_RR8 || op == IR_MOVSX_RR8 ||
                     op == IR_MOVZX_RR16 || op == IR_MOVSX_RR16 ||
                     op == IR_LEA || op == IR_LEA_RIP_RELOC || op == IR_MOV_RIP_GOT || op == IR_MOV_SYM_32S);
                if (is_pure_prod && o.r1 != RSP && o.r1 != RBP) {
                    uint8_t tmp = o.r1;
                    int j = next_non_nop(ops, n, i + 1u);
                    if (j >= 0 && !(ops[j].flags & 1u) && (ops[j].flags & 0x30u) == 0 &&
                        ops[j].r2 == tmp && ops[j].r1 != RSP && ops[j].r1 != RBP) {
                        uint8_t dst = ops[j].r1;
                        if (ops[j].op == IR_MOV_RR64 &&
                            (dst == tmp || is_reg_dead_at(ops, n, (uint32_t)j + 1u, tmp))) {
                            o.r1 = dst;
                            ops[j].op = IR_NOP;
                            if (o.op == IR_MOV_RR64 && o.r1 == o.r2) o.op = IR_NOP;
                            continue;
                        }
                        if (ops[j].op == IR_MOV_RR32 &&
                            (is_zext32_def(o) || op == IR_MOV_RR64) &&
                            (dst == tmp || is_reg_dead_at(ops, n, (uint32_t)j + 1u, tmp))) {
                            if (op == IR_MOV_RR64) o.op = IR_MOV_RR32;
                            o.r1 = dst;
                            ops[j].op = IR_NOP;
                            continue;
                        }
                    }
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
                        is_reg_dead_at(ops, n, (uint32_t)j4 + 1u, RAX) &&
                        is_reg_dead_at(ops, n, (uint32_t)j4 + 1u, R11)) {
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
        // Find a canonical inner loop to vectorize/unroll (32-bit int OR 64-bit size_t, reg-bound OR const-bound)
        int unroll_head = -1, unroll_jcc = -1, unroll_inc = -1, unroll_jmp = -1;
        uint8_t p_i = 0, p_n = 0;
        bool is_64_iv = false, is_const_bound = false;
        uint8_t exit_cc = CC_GE;
        uint64_t const_bound = 0ULL;
        uint16_t loop_body_written = 0u;
        uint32_t body_count = 0u;

        for (uint32_t i = 0; i < n; i++) {
            if (ops[i].op != IR_JMP) continue;
            uint32_t head = (uint32_t)ops[i].imm;
            if (head >= i) continue; // not a back-edge
            // Find first non-NOP at head
            int h0 = next_non_nop(ops, n, head);
            if (h0 < 0 || (uint32_t)h0 >= i) continue;
            uint8_t cmp_op = ops[h0].op;
            bool c_is64 = (cmp_op == IR_CMP_RR64 || cmp_op == IR_CMP_RI64);
            bool c_isconst = (cmp_op == IR_CMP_RI64 || cmp_op == IR_CMP_RI32);
            if (cmp_op != IR_CMP_RR32 && cmp_op != IR_CMP_RR64 &&
                cmp_op != IR_CMP_RI32 && cmp_op != IR_CMP_RI64) continue;
            int h1 = next_non_nop(ops, n, (uint32_t)h0 + 1u);
            if (h1 < 0 || (uint32_t)h1 >= i) continue;
            uint8_t c_cc = ops[h1].r1;
            if (ops[h1].op != IR_JCC) continue;
            if (c_cc != CC_GE && c_cc != CC_AE) continue;
            if (c_isconst) {
                uint64_t cb = c_is64 ? ops[h0].imm : (uint64_t)(uint32_t)ops[h0].imm;
                if (cb < 8ULL || cb > 0x7FFFFFFFULL) continue;
            }
            uint32_t exit_tgt = (uint32_t)ops[h1].imm;
            if (exit_tgt <= i || exit_tgt >= n) continue;

            // Find latch increment right before JMP i
            int inc = -1;
            for (int k = (int)i - 1; k > h1; k--) {
                if (ops[k].op != IR_NOP) { inc = k; break; }
            }
            if (inc < 0) continue;
            uint8_t cand_i = ops[h0].r1 & 15u;
            uint8_t cand_n = c_isconst ? 0xFFu : (ops[h0].r2 & 15u);
            if (cand_i == RAX || cand_i == RCX || cand_i == R11 || cand_i == RSP || cand_i == RBP) continue;
            if (!c_isconst) {
                if (cand_i == cand_n || cand_n == RAX || cand_n == RCX || cand_n == R11 ||
                    cand_n == RSP || cand_n == RBP) continue;
            }
            uint8_t exp_inc = c_is64 ? IR_ADD_RI64 : IR_ADD_RI32;
            if (ops[inc].op != exp_inc || (ops[inc].r1 & 15u) != cand_i || ops[inc].imm != 1ULL) continue;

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
            if (b_written & (1u << cand_i)) continue;
            if (!c_isconst && (b_written & (1u << cand_n))) continue;
            if (b_touched & (1u << R11)) continue;

            unroll_head = (int)head;
            unroll_jcc  = h1;
            unroll_inc  = inc;
            unroll_jmp  = (int)i;
            p_i = cand_i;
            p_n = cand_n;
            is_64_iv = c_is64;
            is_const_bound = c_isconst;
            exit_cc = c_cc;
            const_bound = c_isconst ? (c_is64 ? ops[h0].imm : (uint64_t)(uint32_t)ops[h0].imm) : 0ULL;
            loop_body_written = b_written;
            body_count = bcnt;
            break;
        }

        if (unroll_head >= 0) {
            // ========================================================
            // STAGE 3V (-O3): GPU-Parallel Symbolic 128-bit Auto-Vectorizer!
            // Recognizes unit-stride affine elementwise ops, memcpy/memset loops
            // (u8/i8 VF=16, i32/f32 VF=4, f64 VF=2) and integer sum reductions (i32 VF=4):
            //   - Zero-overflow 64-bit trip-count guard (n - i >= VF)
            //   - Exact runtime alias-overlap versioning (fallback to scalar loop!)
            //   - Scalar epilogue tail for remaining 0..(VF-1) elements
            // ========================================================
            bool vectorized = false;
            bool has_outer_xmm = false;
            bool has_rbp_lea = false;
            for (uint32_t k = 0; k < n; k++) {
                if (ops[k].op == IR_LEA && (ops[k].r2 & 15u) == RBP) has_rbp_lea = true;
                if (k > (uint32_t)unroll_jcc && k < (uint32_t)unroll_inc) continue;
                uint8_t op = ops[k].op;
                if (op >= IR_MOVSD_RR && op <= IR_CVTTSS2SI64) { has_outer_xmm = true; }
            }
            if (!has_outer_xmm) {
                enum : uint8_t { SK_UNK = 0, SK_INV, SK_CONST, SK_STACK_INV, SK_IDX, SK_SCALED, SK_ADDR, SK_LOAD, SK_BIN, SK_BIN_SCALAR, SK_BIN_CONST, SK_BIN_STACK, SK_RED_ADD };
                enum : uint8_t { EK_NONE = 0, EK_I8 = 1, EK_I32 = 2, EK_F32 = 3, EK_F64 = 4 };
                struct SymVal {
                    uint8_t  kind;
                    uint8_t  shift;
                    uint8_t  r1;     // base/inv/lhs_base/acc
                    uint8_t  ek;     // EK_*
                    uint8_t  r2;     // rhs_base/inv/load_base
                    uint8_t  vop;    // IR_V*
                    uint32_t cval;   // constant for SK_CONST / SK_BIN_CONST
                };
                SymVal sgpr[16], sxmm[16], gstk[8], fstk[4];
                for (int r = 0; r < 16; r++) {
                    sgpr[r] = {SK_UNK, 0, 0, 0, 0, 0, 0};
                    sxmm[r] = {SK_UNK, 0, 0, 0, 0, 0, 0};
                    if (r != RAX && r != RCX && r != R11 && r != RSP && r != RBP &&
                        r != p_i && (is_const_bound || r != p_n) &&
                        (loop_body_written & (1u << r)) == 0u) {
                        sgpr[r] = {SK_INV, 0, (uint8_t)r, 0, 0, 0, 0};
                    }
                }
                sgpr[p_i] = {SK_IDX, 0, p_i, 0, 0, 0, 0};
                int gsp = 0, fsp = 0;
                bool sym_ok = true;
                int store_cnt = 0;
                uint8_t st_dst_base = 0, st_ek = 0, st_shift = 0;
                SymVal  st_val = {SK_UNK, 0, 0, 0, 0, 0, 0};
                uint16_t prom_written_mask = 0u;

                for (uint32_t k = (uint32_t)unroll_jcc + 1u; k < (uint32_t)unroll_inc && sym_ok; k++) {
                    const IrOp& o = ops[k];
                    uint8_t op = o.op;
                    if (op == IR_NOP) continue;
                    if ((o.flags & 0x30u) != 0u) { sym_ok = false; break; }
                    uint16_t wg = op_written_gprs(o);
                    for (int r = 0; r < 16; r++) {
                        if ((wg & (1u << r)) && is_prom_or_leaf_reg((uint8_t)r, leaf_prom_mask))
                            prom_written_mask |= (uint16_t)(1u << r);
                    }
                    uint8_t r1 = o.r1 & 15u, r2 = o.r2 & 15u;
                    int32_t disp = (int32_t)(int64_t)o.imm;
                    switch (op) {
                        case IR_MOV_RR64: case IR_MOV_RR32: case IR_MOVSXD_RR:
                            sgpr[r1] = sgpr[r2]; break;
                        case IR_MOVZX_RR8: case IR_MOVSX_RR8:
                            if (sgpr[r2].kind == SK_INV || sgpr[r2].kind == SK_CONST || sgpr[r2].ek == EK_I8)
                                sgpr[r1] = sgpr[r2];
                            else sgpr[r1] = {SK_UNK, 0, 0, 0, 0, 0, 0};
                            break;
                        case IR_MOV_RI32: case IR_MOV_RI64:
                            sgpr[r1] = {SK_CONST, 0, 0, 0, 0, 0, (uint32_t)o.imm}; break;
                        case IR_MOVSS_RR: case IR_MOVSD_RR:
                            sxmm[r1] = sxmm[r2]; break;
                        case IR_SHL_I64:
                            if (sgpr[r1].kind == SK_IDX && (o.r2 == 2u || o.r2 == 3u))
                                sgpr[r1] = {SK_SCALED, o.r2, 0, 0, 0, 0, 0};
                            else sgpr[r1] = {SK_UNK, 0, 0, 0, 0, 0, 0};
                            break;
                        case IR_ADD_RR64:
                            if (sgpr[r1].kind == SK_SCALED && sgpr[r2].kind == SK_INV)
                                sgpr[r1] = {SK_ADDR, sgpr[r1].shift, sgpr[r2].r1, 0, 0, 0, 0};
                            else if (sgpr[r2].kind == SK_SCALED && sgpr[r1].kind == SK_INV)
                                sgpr[r1] = {SK_ADDR, sgpr[r2].shift, sgpr[r1].r1, 0, 0, 0, 0};
                            else if (sgpr[r1].kind == SK_IDX && sgpr[r2].kind == SK_INV)
                                sgpr[r1] = {SK_ADDR, 0u, sgpr[r2].r1, 0, 0, 0, 0};
                            else if (sgpr[r2].kind == SK_IDX && sgpr[r1].kind == SK_INV)
                                sgpr[r1] = {SK_ADDR, 0u, sgpr[r1].r1, 0, 0, 0, 0};
                            else sgpr[r1] = {SK_UNK, 0, 0, 0, 0, 0, 0};
                            break;
                        case IR_PUSH:
                            if (gsp < 8) gstk[gsp++] = sgpr[r1]; else sym_ok = false;
                            break;
                        case IR_POP:
                            if (gsp > 0) sgpr[r1] = gstk[--gsp]; else sym_ok = false;
                            break;
                        case IR_SUB_RI64:
                            if (r1 == RSP && (disp == 8 || disp == 16) && fsp < 4) fstk[fsp++] = {SK_UNK, 0, 0, 0, 0, 0, 0};
                            else sym_ok = false;
                            break;
                        case IR_ADD_RI64:
                            if (r1 == RSP && (disp == 8 || disp == 16) && fsp > 0) fsp--;
                            else sym_ok = false;
                            break;
                        case IR_MOVZX_RM8: case IR_MOVSX_RM8:
                            if (disp == 0 && sgpr[r2].kind == SK_ADDR && sgpr[r2].shift == 0u)
                                sgpr[r1] = {SK_LOAD, 0u, sgpr[r2].r1, EK_I8, 0, 0, 0};
                            else if (!has_rbp_lea && r2 == RBP && disp < 0)
                                sgpr[r1] = {SK_STACK_INV, 0u, 0, EK_I8, 0, 0, (uint32_t)disp};
                            else sym_ok = false;
                            break;
                        case IR_MOVSXD_RM: case IR_MOV_RM32:
                            if (disp == 0 && sgpr[r2].kind == SK_ADDR && sgpr[r2].shift == 2u)
                                sgpr[r1] = {SK_LOAD, 2u, sgpr[r2].r1, EK_I32, 0, 0, 0};
                            else sym_ok = false;
                            break;
                        case IR_MOVSS_XM:
                            if (disp == 0 && sgpr[r2].kind == SK_ADDR && sgpr[r2].shift == 2u)
                                sxmm[r1] = {SK_LOAD, 2u, sgpr[r2].r1, EK_F32, 0, 0, 0};
                            else sym_ok = false;
                            break;
                        case IR_MOVSD_XM:
                            if (r2 == RSP && disp == 0 && fsp > 0)
                                sxmm[r1] = fstk[fsp - 1];
                            else if (disp == 0 && sgpr[r2].kind == SK_ADDR && sgpr[r2].shift == 3u)
                                sxmm[r1] = {SK_LOAD, 3u, sgpr[r2].r1, EK_F64, 0, 0, 0};
                            else sym_ok = false;
                            break;
                        case IR_MOV_MR8:
                            if (disp == 0 && sgpr[r1].kind == SK_ADDR && sgpr[r1].shift == 0u &&
                                ((sgpr[r2].kind == SK_LOAD && sgpr[r2].ek == EK_I8) ||
                                 sgpr[r2].kind == SK_INV || sgpr[r2].kind == SK_CONST || sgpr[r2].kind == SK_STACK_INV ||
                                 ((sgpr[r2].kind == SK_BIN || sgpr[r2].kind == SK_BIN_SCALAR ||
                                   sgpr[r2].kind == SK_BIN_CONST || sgpr[r2].kind == SK_BIN_STACK) &&
                                  sgpr[r2].ek == EK_I8))) {
                                store_cnt++; st_dst_base = sgpr[r1].r1; st_ek = EK_I8; st_shift = 0u;
                                st_val = sgpr[r2];
                            } else sym_ok = false;
                            break;
                        case IR_MOV_MR32:
                            if (disp == 0 && sgpr[r1].kind == SK_ADDR && sgpr[r1].shift == 2u &&
                                (((sgpr[r2].kind == SK_LOAD || sgpr[r2].kind == SK_BIN ||
                                   sgpr[r2].kind == SK_BIN_SCALAR || sgpr[r2].kind == SK_BIN_CONST ||
                                   sgpr[r2].kind == SK_RED_ADD) && sgpr[r2].ek == EK_I32) ||
                                 sgpr[r2].kind == SK_INV || sgpr[r2].kind == SK_CONST)) {
                                store_cnt++; st_dst_base = sgpr[r1].r1; st_ek = EK_I32; st_shift = 2u;
                                if (sgpr[r2].kind == SK_RED_ADD)
                                    st_val = {SK_BIN_SCALAR, 2u, sgpr[r2].r2, EK_I32, sgpr[r2].r1, IR_VADD_I32, 0};
                                else
                                    st_val = sgpr[r2];
                            } else sym_ok = false;
                            break;
                        case IR_MOVSS_MX:
                            if (disp == 0 && sgpr[r1].kind == SK_ADDR && sgpr[r1].shift == 2u &&
                                (sxmm[r2].kind == SK_BIN || sxmm[r2].kind == SK_LOAD) && sxmm[r2].ek == EK_F32) {
                                store_cnt++; st_dst_base = sgpr[r1].r1; st_ek = EK_F32; st_shift = 2u; st_val = sxmm[r2];
                            } else sym_ok = false;
                            break;
                        case IR_MOVSD_MX:
                            if (r1 == RSP && disp == 0 && fsp > 0) {
                                fstk[fsp - 1] = sxmm[r2];
                            } else if (disp == 0 && sgpr[r1].kind == SK_ADDR && sgpr[r1].shift == 3u &&
                                       (sxmm[r2].kind == SK_BIN || sxmm[r2].kind == SK_LOAD) && sxmm[r2].ek == EK_F64) {
                                store_cnt++; st_dst_base = sgpr[r1].r1; st_ek = EK_F64; st_shift = 3u; st_val = sxmm[r2];
                            } else sym_ok = false;
                            break;
                        case IR_ADD_RI32: case IR_SUB_RI32: case IR_AND_RI32: case IR_OR_RI32: case IR_XOR_RI32: {
                            SymVal L = sgpr[r1];
                            if (L.kind == SK_LOAD && (L.ek == EK_I8 || L.ek == EK_I32)) {
                                uint8_t vop = (L.ek == EK_I8)
                                    ? ((op == IR_ADD_RI32) ? IR_VADD_I8 : (op == IR_SUB_RI32) ? IR_VSUB_I8 :
                                       (op == IR_AND_RI32) ? IR_VAND_128 : (op == IR_OR_RI32) ? IR_VOR_128 : IR_VXOR_128)
                                    : ((op == IR_ADD_RI32) ? IR_VADD_I32 : (op == IR_SUB_RI32) ? IR_VSUB_I32 :
                                       (op == IR_AND_RI32) ? IR_VAND_128 : (op == IR_OR_RI32) ? IR_VOR_128 : IR_VXOR_128);
                                sgpr[r1] = {SK_BIN_CONST, L.shift, L.r1, L.ek, 0, vop, (uint32_t)o.imm};
                            } else {
                                sym_ok = false;
                            }
                            break;
                        }
                        case IR_ADD_RR32: case IR_SUB_RR32: case IR_IMUL_RR32:
                        case IR_AND_RR32: case IR_OR_RR32: case IR_XOR_RR32: {
                            bool comm = (op != IR_SUB_RR32);
                            SymVal L = sgpr[r1], R = sgpr[r2];
                            uint8_t ek = (L.kind == SK_LOAD) ? L.ek : (R.kind == SK_LOAD) ? R.ek : EK_NONE;
                            if (ek == EK_I8 && op != IR_IMUL_RR32) {
                                uint8_t vop8 = (op == IR_ADD_RR32) ? IR_VADD_I8 :
                                               (op == IR_SUB_RR32) ? IR_VSUB_I8 :
                                               (op == IR_AND_RR32) ? IR_VAND_128 :
                                               (op == IR_OR_RR32)  ? IR_VOR_128  : IR_VXOR_128;
                                if (L.kind == SK_LOAD && L.ek == EK_I8 && R.kind == SK_LOAD && R.ek == EK_I8)
                                    sgpr[r1] = {SK_BIN, 0u, L.r1, EK_I8, R.r1, vop8, 0};
                                else if (L.kind == SK_LOAD && L.ek == EK_I8 && R.kind == SK_INV)
                                    sgpr[r1] = {SK_BIN_SCALAR, 0u, L.r1, EK_I8, R.r1, vop8, 0};
                                else if (L.kind == SK_LOAD && L.ek == EK_I8 && R.kind == SK_CONST)
                                    sgpr[r1] = {SK_BIN_CONST, 0u, L.r1, EK_I8, 0, vop8, R.cval};
                                else if (L.kind == SK_LOAD && L.ek == EK_I8 && R.kind == SK_STACK_INV)
                                    sgpr[r1] = {SK_BIN_STACK, 0u, L.r1, EK_I8, 0, vop8, R.cval};
                                else if (comm && R.kind == SK_LOAD && R.ek == EK_I8 && L.kind == SK_INV)
                                    sgpr[r1] = {SK_BIN_SCALAR, 0u, R.r1, EK_I8, L.r1, vop8, 0};
                                else if (comm && R.kind == SK_LOAD && R.ek == EK_I8 && L.kind == SK_CONST)
                                    sgpr[r1] = {SK_BIN_CONST, 0u, R.r1, EK_I8, 0, vop8, L.cval};
                                else if (comm && R.kind == SK_LOAD && R.ek == EK_I8 && L.kind == SK_STACK_INV)
                                    sgpr[r1] = {SK_BIN_STACK, 0u, R.r1, EK_I8, 0, vop8, L.cval};
                                else sym_ok = false;
                            } else if (ek == EK_I32) {
                                uint8_t vop = (op == IR_ADD_RR32) ? IR_VADD_I32 :
                                              (op == IR_SUB_RR32) ? IR_VSUB_I32 :
                                              (op == IR_IMUL_RR32) ? IR_VMUL_I32 :
                                              (op == IR_AND_RR32) ? IR_VAND_128 :
                                              (op == IR_OR_RR32)  ? IR_VOR_128  : IR_VXOR_128;
                                if (L.kind == SK_LOAD && L.ek == EK_I32 && R.kind == SK_LOAD && R.ek == EK_I32) {
                                    sgpr[r1] = {SK_BIN, 2u, L.r1, EK_I32, R.r1, vop, 0};
                                } else if (L.kind == SK_LOAD && L.ek == EK_I32 && R.kind == SK_INV) {
                                    if (op == IR_ADD_RR32)
                                        sgpr[r1] = {SK_RED_ADD, 2u, R.r1, EK_I32, L.r1, IR_VADD_I32, 0};
                                    else
                                        sgpr[r1] = {SK_BIN_SCALAR, 2u, L.r1, EK_I32, R.r1, vop, 0};
                                } else if (L.kind == SK_LOAD && L.ek == EK_I32 && R.kind == SK_CONST) {
                                    sgpr[r1] = {SK_BIN_CONST, 2u, L.r1, EK_I32, 0, vop, R.cval};
                                } else if (comm && R.kind == SK_LOAD && R.ek == EK_I32 && L.kind == SK_INV) {
                                    if (op == IR_ADD_RR32)
                                        sgpr[r1] = {SK_RED_ADD, 2u, L.r1, EK_I32, R.r1, IR_VADD_I32, 0};
                                    else
                                        sgpr[r1] = {SK_BIN_SCALAR, 2u, R.r1, EK_I32, L.r1, vop, 0};
                                } else if (comm && R.kind == SK_LOAD && R.ek == EK_I32 && L.kind == SK_CONST) {
                                    sgpr[r1] = {SK_BIN_CONST, 2u, R.r1, EK_I32, 0, vop, L.cval};
                                } else {
                                    sym_ok = false;
                                }
                            } else {
                                sym_ok = false;
                            }
                            break;
                        }
                        case IR_ADDSS: case IR_SUBSS: case IR_MULSS: {
                            uint8_t vop = (op == IR_ADDSS) ? IR_VADD_F32 : (op == IR_SUBSS) ? IR_VSUB_F32 : IR_VMUL_F32;
                            SymVal L = sxmm[r1], R = sxmm[r2];
                            if (L.kind == SK_LOAD && L.ek == EK_F32 && R.kind == SK_LOAD && R.ek == EK_F32)
                                sxmm[r1] = {SK_BIN, 2u, L.r1, EK_F32, R.r1, vop, 0};
                            else sym_ok = false;
                            break;
                        }
                        case IR_ADDSD: case IR_SUBSD: case IR_MULSD: {
                            uint8_t vop = (op == IR_ADDSD) ? IR_VADD_F64 : (op == IR_SUBSD) ? IR_VSUB_F64 : IR_VMUL_F64;
                            SymVal L = sxmm[r1], R = sxmm[r2];
                            if (L.kind == SK_LOAD && L.ek == EK_F64 && R.kind == SK_LOAD && R.ek == EK_F64)
                                sxmm[r1] = {SK_BIN, 3u, L.r1, EK_F64, R.r1, vop, 0};
                            else sym_ok = false;
                            break;
                        }
                        default:
                            sym_ok = false;
                            break;
                    }
                }

                // Case A: Elementwise vector store (`dst[i] = a[i] OP b[i]`, `a[i] OP scalar/const`, `memcpy`, `memset`)
                if (sym_ok && gsp == 0 && fsp == 0 && store_cnt == 1 && prom_written_mask == 0u) {
                    bool is_fill   = (st_val.kind == SK_INV || st_val.kind == SK_CONST || st_val.kind == SK_STACK_INV);
                    bool is_copy   = (st_val.kind == SK_LOAD);
                    bool is_bin2   = (st_val.kind == SK_BIN);
                    bool is_bins   = (st_val.kind == SK_BIN_SCALAR);
                    bool is_binc   = (st_val.kind == SK_BIN_CONST);
                    bool is_binstk = (st_val.kind == SK_BIN_STACK);
                    uint8_t lhs_b  = st_val.r1;
                    uint8_t rhs_b  = st_val.r2;
                    uint8_t vop    = st_val.vop;
                    uint32_t vf    = (st_ek == EK_I8) ? 16u : (st_ek == EK_F64) ? 2u : 4u;
                    bool regs_ok   = (st_dst_base != RAX && st_dst_base != RCX && st_dst_base != R11);
                    if (!is_fill) regs_ok = regs_ok && (lhs_b != RAX && lhs_b != RCX && lhs_b != R11);
                    if (st_val.kind == SK_INV) regs_ok = regs_ok && (lhs_b != RAX && lhs_b != RCX && lhs_b != R11);
                    if (is_bin2 || is_bins) regs_ok = regs_ok && (rhs_b != RAX && rhs_b != RCX && rhs_b != R11);
                    if (regs_ok) {
                        uint32_t extra = 84u;
                        uint32_t new_n = n + extra;
                        uint32_t new_off = atomicAdd(d_ir_bump, new_n);
                        if (new_off + new_n <= ir_arena_cap) {
                            IrOp* nops = d_ir_arena + new_off;
                            uint16_t old_to_new[512];
                            uint32_t w = 0u;
                            uint32_t j_to_scalar[8];
                            int nj_sc = 0;

                            for (uint32_t k = 0; k < (uint32_t)unroll_head; k++) {
                                old_to_new[k] = (uint16_t)w;
                                nops[w++] = ops[k];
                            }

                            // Entry guard: if p_i >= bound or (bound - p_i) < VF -> L_scalar
                            uint32_t l_entry = w;
                            old_to_new[unroll_head] = (uint16_t)l_entry;
                            uint8_t rem_lt_cc = (exit_cc == CC_AE) ? CC_B : CC_L;
                            if (is_const_bound) {
                                nops[w++] = {is_64_iv ? IR_CMP_RI64 : IR_CMP_RI32, p_i, 0, 1u, 0, const_bound};
                            } else {
                                nops[w++] = {is_64_iv ? IR_CMP_RR64 : IR_CMP_RR32, p_i, p_n, 1u, 0, 0};
                            }
                            j_to_scalar[nj_sc++] = w;
                            nops[w++] = {IR_JCC, exit_cc, 0, 0, 0, 0};
                            if (is_const_bound) {
                                nops[w++] = {IR_MOV_RI64, R11, 0, 0, 0, const_bound};
                            } else if (is_64_iv) {
                                nops[w++] = {IR_MOV_RR64, R11, p_n, 0, 0, 0};
                            } else {
                                nops[w++] = {IR_MOVSXD_RR, R11, p_n, 0, 0, 0};
                            }
                            if (is_64_iv) {
                                nops[w++] = {IR_MOV_RR64, RAX, p_i, 0, 0, 0};
                            } else if (exit_cc == CC_AE) {
                                nops[w++] = {IR_MOV_RR32, RAX, p_i, 0, 0, 0};
                            } else {
                                nops[w++] = {IR_MOVSXD_RR, RAX, p_i, 0, 0, 0};
                            }
                            nops[w++] = {IR_SUB_RR64, R11, RAX, 0, 0, 0};
                            nops[w++] = {IR_CMP_RI64, R11, 0, 0, 0, (uint64_t)vf};
                            j_to_scalar[nj_sc++] = w;
                            nops[w++] = {IR_JCC, rem_lt_cc, 0, 0, 0, 0};

                            // Runtime alias check (skipped for pure fill/memset with no source ptrs!)
                            if (!is_fill) {
                                if (st_shift > 0u) nops[w++] = {IR_SHL_I64, R11, st_shift, 0, 0, 0};
                                auto emit_alias_check = [&](uint8_t src_b) {
                                    if (src_b == st_dst_base) return; // in-place (dst == src) is 100% safe!
                                    nops[w++] = {IR_MOV_RR64, RAX, st_dst_base, 0, 0, 0};
                                    nops[w++] = {IR_SUB_RR64, RAX, src_b, 0, 0, 0};
                                    nops[w++] = {IR_CMP_RI64, RAX, 0, 0, 0, 0ULL};
                                    uint32_t j_eq = w;
                                    nops[w++] = {IR_JCC, CC_E, 0, 0, 0, 0};
                                    nops[w++] = {IR_CMP_RR64, RAX, R11, 0, 0, 0};
                                    j_to_scalar[nj_sc++] = w;
                                    nops[w++] = {IR_JCC, CC_B, 0, 0, 0, 0};
                                    nops[w++] = {IR_MOV_RR64, RCX, src_b, 0, 0, 0};
                                    nops[w++] = {IR_SUB_RR64, RCX, st_dst_base, 0, 0, 0};
                                    nops[w++] = {IR_CMP_RR64, RCX, R11, 0, 0, 0};
                                    j_to_scalar[nj_sc++] = w;
                                    nops[w++] = {IR_JCC, CC_B, 0, 0, 0, 0};
                                    nops[j_eq].imm = (uint64_t)w;
                                };
                                emit_alias_check(lhs_b);
                                if (is_bin2 && rhs_b != lhs_b) emit_alias_check(rhs_b);
                            }

                            uint8_t dup_op = (st_ek == EK_I8) ? IR_VDUP8 : IR_VDUP32;
                            if (st_val.kind == SK_INV) {
                                nops[w++] = {dup_op, 2u, lhs_b, 0, 0, 0};
                            } else if (st_val.kind == SK_CONST) {
                                if (st_val.cval == 0u) {
                                    nops[w++] = {IR_VZERO, 2u, 0, 0, 0, 0};
                                } else {
                                    nops[w++] = {IR_MOV_RI32, RAX, 0, 0, 0, (uint64_t)st_val.cval};
                                    nops[w++] = {dup_op, 2u, RAX, 0, 0, 0};
                                }
                            } else if (st_val.kind == SK_STACK_INV || is_binstk) {
                                nops[w++] = {IR_MOVZX_RM8, RAX, RBP, 0, 0, (uint64_t)(int64_t)(int32_t)st_val.cval};
                                nops[w++] = {dup_op, 2u, RAX, 0, 0, 0};
                            } else if (is_bins) {
                                nops[w++] = {dup_op, 2u, rhs_b, 0, 0, 0};
                            } else if (is_binc) {
                                nops[w++] = {IR_MOV_RI32, RAX, 0, 0, 0, (uint64_t)st_val.cval};
                                nops[w++] = {dup_op, 2u, RAX, 0, 0, 0};
                            }

                            // Vectorized 128-bit SIMD loop (VF = 16 for i8, 4 for i32/f32, 2 for f64)
                            uint32_t l_vec = w;
                            if (is_const_bound) {
                                nops[w++] = {IR_MOV_RI64, R11, 0, 1u, 0, const_bound};
                            } else if (is_64_iv) {
                                nops[w++] = {IR_MOV_RR64, R11, p_n, 1u, 0, 0};
                            } else {
                                nops[w++] = {IR_MOVSXD_RR, R11, p_n, 1u, 0, 0};
                            }
                            if (is_64_iv) {
                                nops[w++] = {IR_MOV_RR64, RAX, p_i, 0, 0, 0};
                            } else if (exit_cc == CC_AE) {
                                nops[w++] = {IR_MOV_RR32, RAX, p_i, 0, 0, 0};
                            } else {
                                nops[w++] = {IR_MOVSXD_RR, RAX, p_i, 0, 0, 0};
                            }
                            nops[w++] = {IR_SUB_RR64, R11, RAX, 0, 0, 0};
                            nops[w++] = {IR_CMP_RI64, R11, 0, 0, 0, (uint64_t)vf};
                            j_to_scalar[nj_sc++] = w;
                            nops[w++] = {IR_JCC, rem_lt_cc, 0, 0, 0, 0};
                            if (st_shift > 0u) nops[w++] = {IR_SHL_I64, RAX, st_shift, 0, 0, 0};
                            if (is_fill) {
                                nops[w++] = {IR_MOV_RR64, RCX, st_dst_base, 0, 0, 0};
                                nops[w++] = {IR_ADD_RR64, RCX, RAX, 0, 0, 0};
                                nops[w++] = {IR_VST128, RCX, 2u, 0, 0, 0};
                            } else if (is_copy) {
                                nops[w++] = {IR_MOV_RR64, RCX, lhs_b, 0, 0, 0};
                                nops[w++] = {IR_ADD_RR64, RCX, RAX, 0, 0, 0};
                                nops[w++] = {IR_VLD128, 0u, RCX, 0, 0, 0};
                                nops[w++] = {IR_MOV_RR64, RCX, st_dst_base, 0, 0, 0};
                                nops[w++] = {IR_ADD_RR64, RCX, RAX, 0, 0, 0};
                                nops[w++] = {IR_VST128, RCX, 0u, 0, 0, 0};
                            } else {
                                nops[w++] = {IR_MOV_RR64, RCX, lhs_b, 0, 0, 0};
                                nops[w++] = {IR_ADD_RR64, RCX, RAX, 0, 0, 0};
                                nops[w++] = {IR_VLD128, 0u, RCX, 0, 0, 0};
                                if (is_bin2) {
                                    nops[w++] = {IR_MOV_RR64, R11, rhs_b, 0, 0, 0};
                                    nops[w++] = {IR_ADD_RR64, R11, RAX, 0, 0, 0};
                                    nops[w++] = {IR_VLD128, 1u, R11, 0, 0, 0};
                                    nops[w++] = {vop, 0u, 1u, 0, 0, 0};
                                } else {
                                    nops[w++] = {vop, 0u, 2u, 0, 0, 0};
                                }
                                nops[w++] = {IR_MOV_RR64, RCX, st_dst_base, 0, 0, 0};
                                nops[w++] = {IR_ADD_RR64, RCX, RAX, 0, 0, 0};
                                nops[w++] = {IR_VST128, RCX, 0u, 0, 0, 0};
                            }
                            nops[w++] = {is_64_iv ? IR_ADD_RI64 : IR_ADD_RI32, p_i, 0, 0, 0, (uint64_t)vf};
                            uint32_t vec_jmp_idx = w;
                            nops[w++] = {IR_JMP, 0, 0, 0, 0, (uint64_t)l_vec};

                            // Scalar epilogue & alias fallback loop
                            uint32_t l_scalar = w;
                            for (int j = 0; j < nj_sc; j++) nops[j_to_scalar[j]].imm = (uint64_t)l_scalar;
                            for (uint32_t k = (uint32_t)unroll_head; k < n; k++) {
                                if (k > (uint32_t)unroll_head) old_to_new[k] = (uint16_t)w;
                                IrOp cp = ops[k];
                                if (k == (uint32_t)unroll_head) cp.flags |= 1u;
                                nops[w++] = cp;
                            }
                            uint32_t scalar_jmp_new = old_to_new[unroll_jmp];
                            for (uint32_t k = 0; k < w; k++) {
                                if (k < l_scalar && k >= l_entry) continue;
                                if (k == vec_jmp_idx) continue;
                                if (k == scalar_jmp_new) { nops[k].imm = (uint64_t)l_scalar; continue; }
                                uint8_t op = nops[k].op;
                                if (is_branch_target_op(op) && nops[k].imm < n) {
                                    nops[k].imm = (uint64_t)old_to_new[(uint32_t)nops[k].imm];
                                }
                            }
                            fm.ir_off = new_off;
                            fm.ir_len = w;
                            vectorized = true;
                        }
                    }
                }
                // Case B: Integer sum reduction (`sum += a[i]`, VF=4, bit-identical wrapping i32!)
                else if (!is_64_iv && !is_const_bound && exit_cc == CC_GE &&
                         sym_ok && gsp == 0 && fsp == 0 && store_cnt == 0 &&
                         prom_written_mask != 0u && (prom_written_mask & (prom_written_mask - 1u)) == 0u) {
                    uint8_t p_acc = (uint8_t)(__ffs((int)prom_written_mask) - 1);
                    if (sgpr[p_acc].kind == SK_RED_ADD && sgpr[p_acc].r1 == p_acc) {
                        uint8_t load_b = sgpr[p_acc].r2;
                        if (load_b != RAX && load_b != RCX && load_b != R11 && load_b != p_acc &&
                            p_acc != RAX && p_acc != RCX && p_acc != R11) {
                            uint32_t extra = 32u;
                            uint32_t new_n = n + extra;
                            uint32_t new_off = atomicAdd(d_ir_bump, new_n);
                            if (new_off + new_n <= ir_arena_cap) {
                                IrOp* nops = d_ir_arena + new_off;
                                uint16_t old_to_new[512];
                                uint32_t w = 0u;
                                for (uint32_t k = 0; k < (uint32_t)unroll_head; k++) {
                                    old_to_new[k] = (uint16_t)w;
                                    nops[w++] = ops[k];
                                }
                                uint32_t l_entry = w;
                                old_to_new[unroll_head] = (uint16_t)l_entry;
                                nops[w++] = {IR_CMP_RR32, p_i, p_n, 1u, 0, 0};
                                uint32_t j_ge = w;
                                nops[w++] = {IR_JCC, CC_GE, 0, 0, 0, 0};
                                nops[w++] = {IR_MOVSXD_RR, R11, p_n, 0, 0, 0};
                                nops[w++] = {IR_MOVSXD_RR, RAX, p_i, 0, 0, 0};
                                nops[w++] = {IR_SUB_RR64, R11, RAX, 0, 0, 0};
                                nops[w++] = {IR_CMP_RI64, R11, 0, 0, 0, 4ULL};
                                uint32_t j_lt = w;
                                nops[w++] = {IR_JCC, CC_L, 0, 0, 0, 0};
                                nops[w++] = {IR_VZERO, 0u, 0, 0, 0, 0};

                                uint32_t l_vec = w;
                                nops[w++] = {IR_MOVSXD_RR, R11, p_n, 1u, 0, 0};
                                nops[w++] = {IR_MOVSXD_RR, RAX, p_i, 0, 0, 0};
                                nops[w++] = {IR_SUB_RR64, R11, RAX, 0, 0, 0};
                                nops[w++] = {IR_CMP_RI64, R11, 0, 0, 0, 4ULL};
                                uint32_t j_hadd = w;
                                nops[w++] = {IR_JCC, CC_L, 0, 0, 0, 0};
                                nops[w++] = {IR_SHL_I64, RAX, 2u, 0, 0, 0};
                                nops[w++] = {IR_ADD_RR64, RAX, load_b, 0, 0, 0};
                                nops[w++] = {IR_VLD128, 1u, RAX, 0, 0, 0};
                                nops[w++] = {IR_VADD_I32, 0u, 1u, 0, 0, 0};
                                nops[w++] = {IR_ADD_RI32, p_i, 0, 0, 0, 4ULL};
                                nops[w++] = {IR_JMP, 0, 0, 0, 0, (uint64_t)l_vec};

                                uint32_t l_hadd = w;
                                nops[j_hadd].imm = (uint64_t)l_hadd;
                                nops[w++] = {IR_VHADD_I32, RAX, 0u, 1u, 0, 0};
                                nops[w++] = {IR_ADD_RR32, p_acc, RAX, 0, 0, 0};
                                nops[w++] = {IR_MOVSXD_RR, p_acc, p_acc, 0, 0, 0};

                                uint32_t l_scalar = w;
                                nops[j_ge].imm = (uint64_t)l_scalar;
                                nops[j_lt].imm = (uint64_t)l_scalar;
                                for (uint32_t k = (uint32_t)unroll_head; k < n; k++) {
                                    if (k > (uint32_t)unroll_head) old_to_new[k] = (uint16_t)w;
                                    IrOp cp = ops[k];
                                    if (k == (uint32_t)unroll_head) cp.flags |= 1u;
                                    nops[w++] = cp;
                                }
                                uint32_t scalar_jmp_new = old_to_new[unroll_jmp];
                                for (uint32_t k = 0; k < w; k++) {
                                    if (k < l_scalar && k >= l_entry) continue;
                                    if (k == scalar_jmp_new) { nops[k].imm = (uint64_t)l_scalar; continue; }
                                    uint8_t op = nops[k].op;
                                    if (is_branch_target_op(op) && nops[k].imm < n) {
                                        nops[k].imm = (uint64_t)old_to_new[(uint32_t)nops[k].imm];
                                    }
                                }
                                fm.ir_off = new_off;
                                fm.ir_len = w;
                                vectorized = true;
                            }
                        }
                    }
                }
            }

            if (!vectorized && !is_64_iv && !is_const_bound && exit_cc == CC_GE) {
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
                    if (is_branch_target_op(op) && nops[k].imm < n) {
                        uint32_t old_t = (uint32_t)nops[k].imm;
                        nops[k].imm = (uint64_t)old_to_new[old_t];
                    }
                }
                fm.ir_off = new_off;
                fm.ir_len = w;
            }
            } // end if (!vectorized)
        }
    }

    // ========================================================
    // STAGE 4 (-O2+): GPU-Parallel Windowed List Instruction Scheduler!
    // Intra-basic-block DAG scheduling (W <= 32) hiding load/mul/fp latency
    // while strictly preserving RAW/WAR/WAW, XMM, NZCV/EFLAGS, IR_SETCC
    // adjacency, and conservative memory alias order.
    // ========================================================
    if (opt_level >= 2u) {
        ops = d_ir_arena + fm.ir_off;
        n   = fm.ir_len;
        if (n >= 4u && n <= 16384u) {
            // Rebuild exact branch-target bits after Stage 3
            for (uint32_t i = 0; i < n; i++) ops[i].flags &= ~1u;
            for (uint32_t i = 0; i < n; i++) {
                uint8_t op = ops[i].op;
                if (is_branch_target_op(op) && ops[i].imm < n) {
                    ops[(uint32_t)ops[i].imm].flags |= 1u;
                }
            }

            // Collect address-taken stack ranges (IR_LEA RBP) for sound stack disambiguation
            bool s_untracked_lea = false;
            int32_t s_lea_d[16], s_lea_s[16];
            int s_nlea = 0;
            for (uint32_t i = 0; i < n; i++) {
                const IrOp& o = ops[i];
                if (o.op == IR_LEA && o.r2 == RBP) {
                    int32_t d = (int32_t)(int64_t)o.imm;
                    if (s_nlea < 16) {
                        s_lea_d[s_nlea] = d;
                        s_lea_s[s_nlea] = o.aux ? (int32_t)o.aux : 1024;
                        s_nlea++;
                    } else {
                        s_untracked_lea = true;
                    }
                }
            }

            struct SchedInfo {
                uint16_t r_gpr;
                uint16_t w_gpr;
                uint16_t r_xmm;
                uint16_t w_xmm;
                uint8_t  flags_rw;   // bit0=read, bit1=write
                uint8_t  mem_kind;   // 0=none, 1=load, 2=store
                uint8_t  mem_base;
                uint8_t  mem_size;
                uint8_t  latency;
                bool     is_barrier;
            };

            auto get_sched_info = [](const IrOp& o) -> SchedInfo {
                SchedInfo s = {0, 0, 0, 0, 0, 0, 0, 0, 1, false};
                uint8_t op = o.op;
                if ((o.flags & 0x30u) != 0u) { s.is_barrier = true; return s; }
                // Keep RSP-touching ops (e.g. call align-wrappers `mov r11, rsp; sub rsp, 16; and rsp, -16; mov [rsp], r11`)
                // strictly contiguous so lower_push_pop and AArch64 align-wrap elision never break!
                if ((op_touched_gprs(o) & (1u << RSP)) != 0u) { s.is_barrier = true; return s; }
                uint16_t b1 = (uint16_t)(1u << (o.r1 & 15u));
                uint16_t b2 = (uint16_t)(1u << (o.r2 & 15u));
                switch (op) {
                    case IR_NOP:
                        return s;
                    case IR_UD2: case IR_RET: case IR_LEAVE:
                    case IR_PUSH: case IR_POP: case IR_PROLOGUE_SUB_RSP:
                    case IR_JMP: case IR_JCC: case IR_SETCC:
                    case IR_CALL_SYM: case IR_CALL_R64:
                    case IR_REP_MOVSB: case IR_REP_STOSB:
                    case IR_IDIV64: case IR_DIV64: case IR_IDIV32: case IR_DIV32:
                    case IR_ASM_BARRIER: case IR_INLINE_ASM: case IR_CLABEL: case IR_RAW_BYTES:
                        s.is_barrier = true;
                        return s;

                    case IR_MOV_RR64: case IR_MOV_RR32:
                    case IR_MOVSX_RR8: case IR_MOVZX_RR8:
                    case IR_MOVSX_RR16: case IR_MOVZX_RR16: case IR_MOVSXD_RR:
                    case IR_LEA:
                        s.r_gpr = b2; s.w_gpr = b1; s.latency = 1; break;

                    case IR_MOV_RI64: case IR_MOV_RI32:
                        s.w_gpr = b1;
                        if (o.imm == 0ULL) s.flags_rw = 2; // x86-64 lowers imm==0 to `xor r32, r32` (clobbers EFLAGS)
                        s.latency = 1; break;
                    case IR_LEA_RIP_RELOC: case IR_MOV_SYM_32S:
                        s.w_gpr = b1; s.latency = 1; break;

                    case IR_MOV_RIP_GOT:
                        s.w_gpr = b1; s.latency = 4; break;

                    case IR_MOV_RM64:
                        s.r_gpr = b2; s.w_gpr = b1; s.mem_kind = 1; s.mem_base = o.r2 & 15u; s.mem_size = 8; s.latency = 4; break;
                    case IR_MOV_RM32: case IR_MOVSXD_RM:
                        s.r_gpr = b2; s.w_gpr = b1; s.mem_kind = 1; s.mem_base = o.r2 & 15u; s.mem_size = 4; s.latency = 4; break;
                    case IR_MOVSX_RM16: case IR_MOVZX_RM16:
                        s.r_gpr = b2; s.w_gpr = b1; s.mem_kind = 1; s.mem_base = o.r2 & 15u; s.mem_size = 2; s.latency = 4; break;
                    case IR_MOVSX_RM8: case IR_MOVZX_RM8:
                        s.r_gpr = b2; s.w_gpr = b1; s.mem_kind = 1; s.mem_base = o.r2 & 15u; s.mem_size = 1; s.latency = 4; break;

                    case IR_MOV_MR64:
                        s.r_gpr = (uint16_t)(b1 | b2); s.mem_kind = 2; s.mem_base = o.r1 & 15u; s.mem_size = 8; s.latency = 1; break;
                    case IR_MOV_MR32:
                        s.r_gpr = (uint16_t)(b1 | b2); s.mem_kind = 2; s.mem_base = o.r1 & 15u; s.mem_size = 4; s.latency = 1; break;
                    case IR_MOV_MR16:
                        s.r_gpr = (uint16_t)(b1 | b2); s.mem_kind = 2; s.mem_base = o.r1 & 15u; s.mem_size = 2; s.latency = 1; break;
                    case IR_MOV_MR8:
                        s.r_gpr = (uint16_t)(b1 | b2); s.mem_kind = 2; s.mem_base = o.r1 & 15u; s.mem_size = 1; s.latency = 1; break;

                    case IR_ADD_RR64: case IR_SUB_RR64: case IR_AND_RR64: case IR_OR_RR64: case IR_XOR_RR64:
                    case IR_ADD_RR32: case IR_SUB_RR32: case IR_AND_RR32: case IR_OR_RR32: case IR_XOR_RR32:
                        s.r_gpr = (uint16_t)(b1 | b2); s.w_gpr = b1; s.flags_rw = 2; s.latency = 1; break;

                    case IR_CMP_RR64: case IR_TEST_RR64: case IR_CMP_RR32: case IR_TEST_RR32:
                        s.r_gpr = (uint16_t)(b1 | b2); s.flags_rw = 2; s.latency = 1; break;

                    case IR_ADD_RI64: case IR_OR_RI64: case IR_AND_RI64: case IR_SUB_RI64: case IR_XOR_RI64:
                    case IR_ADD_RI32: case IR_OR_RI32: case IR_AND_RI32: case IR_SUB_RI32: case IR_XOR_RI32:
                        s.r_gpr = b1; s.w_gpr = b1; s.flags_rw = 2; s.latency = 1; break;

                    case IR_CMP_RI64: case IR_CMP_RI32:
                        s.r_gpr = b1; s.flags_rw = 2; s.latency = 1; break;

                    case IR_IMUL_RR64: case IR_IMUL_RR32:
                        s.r_gpr = (uint16_t)(b1 | b2); s.w_gpr = b1; s.flags_rw = 2; s.latency = 3; break;
                    case IR_IMUL_RRI64:
                        s.r_gpr = b2; s.w_gpr = b1; s.flags_rw = 2; s.latency = 3; break;
                    case IR_MUL64:
                        s.r_gpr = (uint16_t)((1u << RAX) | b1);
                        s.w_gpr = (uint16_t)((1u << RAX) | (1u << RDX));
                        s.flags_rw = 2; s.latency = 3; break;
                    case IR_CQO: case IR_CDQ:
                        s.r_gpr = (uint16_t)(1u << RAX);
                        s.w_gpr = (uint16_t)(1u << RDX);
                        s.latency = 1; break;

                    case IR_NEG64: case IR_NEG32:
                        s.r_gpr = b1; s.w_gpr = b1; s.flags_rw = 2; s.latency = 1; break;
                    case IR_NOT64: case IR_NOT32: case IR_BSWAP32: case IR_BSWAP64:
                        s.r_gpr = b1; s.w_gpr = b1; s.latency = 1; break;

                    case IR_SHL_CL64: case IR_SHR_CL64: case IR_SAR_CL64:
                    case IR_SHL_CL32: case IR_SHR_CL32: case IR_SAR_CL32:
                        s.r_gpr = (uint16_t)(b1 | (1u << RCX)); s.w_gpr = b1; s.flags_rw = 2; s.latency = 1; break;
                    case IR_SHL_I64: case IR_SHR_I64: case IR_SAR_I64:
                        s.r_gpr = b1; s.w_gpr = b1; s.flags_rw = 2; s.latency = 1; break;

                    case IR_BSR32: case IR_BSR64: case IR_BSF32: case IR_BSF64:
                    case IR_POPCNT32: case IR_POPCNT64:
                        s.r_gpr = b2; s.w_gpr = b1; s.flags_rw = 2; s.latency = 2; break;

                    case IR_MOVSD_RR: case IR_MOVSS_RR: case IR_CVTSS2SD: case IR_CVTSD2SS:
                        s.r_xmm = b2; s.w_xmm = b1; s.latency = 2; break;
                    case IR_MOVSD_XM:
                        s.r_gpr = b2; s.w_xmm = b1; s.mem_kind = 1; s.mem_base = o.r2 & 15u; s.mem_size = 8; s.latency = 4; break;
                    case IR_MOVSS_XM:
                        s.r_gpr = b2; s.w_xmm = b1; s.mem_kind = 1; s.mem_base = o.r2 & 15u; s.mem_size = 4; s.latency = 4; break;
                    case IR_MOVSD_MX:
                        s.r_gpr = b1; s.r_xmm = b2; s.mem_kind = 2; s.mem_base = o.r1 & 15u; s.mem_size = 8; s.latency = 1; break;
                    case IR_MOVSS_MX:
                        s.r_gpr = b1; s.r_xmm = b2; s.mem_kind = 2; s.mem_base = o.r1 & 15u; s.mem_size = 4; s.latency = 1; break;
                    case IR_MOVQ_XR: case IR_MOVD_XR: case IR_CVTSI2SD64: case IR_CVTSI2SS64:
                        s.r_gpr = b2; s.w_xmm = b1; s.latency = 3; break;
                    case IR_MOVQ_RX: case IR_MOVD_RX: case IR_CVTTSD2SI64: case IR_CVTTSS2SI64:
                        s.r_xmm = b2; s.w_gpr = b1; s.latency = 3; break;
                    case IR_ADDSD: case IR_SUBSD: case IR_MULSD:
                    case IR_ADDSS: case IR_SUBSS: case IR_MULSS:
                        s.r_xmm = (uint16_t)(b1 | b2); s.w_xmm = b1; s.latency = 3; break;
                    case IR_DIVSD: case IR_DIVSS:
                        s.r_xmm = (uint16_t)(b1 | b2); s.w_xmm = b1; s.latency = 10; break;
                    case IR_PXOR_XX:
                        s.r_xmm = (uint16_t)(b1 | b2); s.w_xmm = b1; s.latency = 1; break;
                    case IR_UCOMISD: case IR_UCOMISS:
                        s.r_xmm = (uint16_t)(b1 | b2); s.flags_rw = 2; s.latency = 2; break;
                    // 128-bit Packed SIMD
                    case IR_VLD128:
                        s.r_gpr = b2; s.w_xmm = (uint16_t)(1u << (o.r1 & 7u));
                        s.mem_kind = 1; s.mem_base = o.r2 & 15u; s.mem_size = 16; s.latency = 4; break;
                    case IR_VST128:
                        s.r_gpr = b1; s.r_xmm = (uint16_t)(1u << (o.r2 & 7u));
                        s.mem_kind = 2; s.mem_base = o.r1 & 15u; s.mem_size = 16; s.latency = 1; break;
                    case IR_VDUP8: case IR_VDUP32:
                        s.r_gpr = b2; s.w_xmm = (uint16_t)(1u << (o.r1 & 7u)); s.latency = 2; break;
                    case IR_VZERO:
                        s.w_xmm = (uint16_t)(1u << (o.r1 & 7u)); s.latency = 1; break;
                    case IR_VADD_I8: case IR_VSUB_I8:
                    case IR_VADD_I32: case IR_VSUB_I32: case IR_VAND_128: case IR_VOR_128: case IR_VXOR_128:
                        s.r_xmm = (uint16_t)((1u << (o.r1 & 7u)) | (1u << (o.r2 & 7u)));
                        s.w_xmm = (uint16_t)(1u << (o.r1 & 7u)); s.latency = 2; break;
                    case IR_VMUL_I32: case IR_VADD_F32: case IR_VSUB_F32: case IR_VMUL_F32:
                    case IR_VADD_F64: case IR_VSUB_F64: case IR_VMUL_F64:
                        s.r_xmm = (uint16_t)((1u << (o.r1 & 7u)) | (1u << (o.r2 & 7u)));
                        s.w_xmm = (uint16_t)(1u << (o.r1 & 7u)); s.latency = 3; break;
                    case IR_VHADD_I32:
                        s.r_xmm = (uint16_t)(1u << (o.r2 & 7u));
                        s.w_xmm = (uint16_t)((1u << (o.r2 & 7u)) | (1u << 7u));
                        s.w_gpr = b1; s.latency = 4; break;
                    default:
                        s.is_barrier = true; break;
                }
                if (s.w_gpr & (1u << RSP)) s.is_barrier = true;
                return s;
            };

            auto is_non_escaped_local = [&](uint8_t base, int32_t disp, uint8_t sz) -> bool {
                if (base != RBP || disp >= 0 || s_untracked_lea) return false;
                for (int l = 0; l < s_nlea; l++) {
                    if (disp < s_lea_d[l] + s_lea_s[l] && disp + (int32_t)sz > s_lea_d[l]) return false;
                }
                return true;
            };

            uint32_t pos = 0u;
            while (pos < n) {
                SchedInfo s0 = get_sched_info(ops[pos]);
                if (s0.is_barrier) { pos++; continue; }

                // Collect maximal straight-line scheduling window [win_s .. win_e) with <= 32 non-NOP ops
                uint32_t win_s = pos;
                bool win_had_target = ((ops[win_s].flags & 1u) != 0u);
                IrOp      wops[32];
                SchedInfo winfo[32];
                int       m = 0;
                uint32_t  win_e = win_s;

                while (win_e < n && m < 32) {
                    if (win_e > win_s && (ops[win_e].flags & 1u)) break;
                    SchedInfo si = get_sched_info(ops[win_e]);
                    if (si.is_barrier) break;
                    if (ops[win_e].op != IR_NOP) {
                        wops[m]  = ops[win_e];
                        winfo[m] = si;
                        m++;
                    }
                    win_e++;
                }

                // Preserve ARM64/x86 {flag-producer, IR_SETCC} strict adjacency!
                if (win_e < n && ops[win_e].op == IR_SETCC && win_e > win_s) {
                    uint32_t pin = win_e - 1u;
                    if (ops[pin].op != IR_NOP && m > 0) m--;
                    win_e = pin;
                }

                if (m >= 3) {
                    uint32_t pred_mask[32];
                    uint32_t succ_mask[32];
                    uint32_t raw_mask[32];
                    for (int a = 0; a < m; a++) { pred_mask[a] = 0u; succ_mask[a] = 0u; raw_mask[a] = 0u; }

                    for (int a = 0; a < m; a++) {
                        uint16_t modified_between = 0u;
                        for (int b = a + 1; b < m; b++) {
                            bool raw = ((winfo[a].w_gpr & winfo[b].r_gpr) != 0u) ||
                                       ((winfo[a].w_xmm & winfo[b].r_xmm) != 0u);
                            bool war = ((winfo[a].r_gpr & winfo[b].w_gpr) != 0u) ||
                                       ((winfo[a].r_xmm & winfo[b].w_xmm) != 0u);
                            bool waw = ((winfo[a].w_gpr & winfo[b].w_gpr) != 0u) ||
                                       ((winfo[a].w_xmm & winfo[b].w_xmm) != 0u);
                            // Strict flag-writer ordering (preserves final CMP/TEST before JCC)
                            bool flg = ((winfo[a].flags_rw & 2u) != 0u && (winfo[b].flags_rw & 3u) != 0u) ||
                                       ((winfo[a].flags_rw & 1u) != 0u && (winfo[b].flags_rw & 2u) != 0u);
                            bool mem = false;
                            if (winfo[a].mem_kind != 0u && winfo[b].mem_kind != 0u &&
                                (winfo[a].mem_kind == 2u || winfo[b].mem_kind == 2u)) {
                                int32_t da = (int32_t)(int64_t)wops[a].imm;
                                int32_t db = (int32_t)(int64_t)wops[b].imm;
                                bool same_base_unmod = (winfo[a].mem_base == winfo[b].mem_base) &&
                                                       ((modified_between & (1u << winfo[a].mem_base)) == 0u);
                                if (same_base_unmod) {
                                    bool disjoint = (da + (int32_t)winfo[a].mem_size <= db) ||
                                                    (db + (int32_t)winfo[b].mem_size <= da);
                                    mem = !disjoint;
                                } else {
                                    bool la = is_non_escaped_local(winfo[a].mem_base, da, winfo[a].mem_size);
                                    bool lb = is_non_escaped_local(winfo[b].mem_base, db, winfo[b].mem_size);
                                    // Non-escaped local stack slot cannot alias a non-RBP pointer
                                    if ((la && winfo[b].mem_base != RBP) || (lb && winfo[a].mem_base != RBP)) {
                                        mem = false;
                                    } else {
                                        mem = true;
                                    }
                                }
                            }
                            if (raw || war || waw || flg || mem) {
                                pred_mask[b] |= (1u << a);
                                succ_mask[a] |= (1u << b);
                                if (raw || (mem && winfo[a].mem_kind == 2u && winfo[b].mem_kind == 1u)) {
                                    raw_mask[a] |= (1u << b);
                                }
                            }
                            modified_between |= winfo[b].w_gpr;
                        }
                    }

                    // Backward critical-path height
                    uint16_t height[32];
                    for (int a = m - 1; a >= 0; a--) {
                        uint16_t h = winfo[a].latency;
                        uint32_t sm = succ_mask[a];
                        while (sm) {
                            int b = __ffs((int)sm) - 1;
                            sm &= (sm - 1u);
                            uint16_t elat = (raw_mask[a] & (1u << b)) ? winfo[a].latency : 1u;
                            uint16_t cand = (uint16_t)(elat + height[b]);
                            if (cand > h) h = cand;
                        }
                        height[a] = h;
                    }

                    // Forward greedy list scheduling
                    uint32_t scheduled = 0u;
                    uint16_t ready_cyc[32];
                    for (int a = 0; a < m; a++) ready_cyc[a] = 0u;
                    uint16_t cur_cyc = 0u;
                    uint8_t  order[32];
                    bool     changed = false;

                    for (int step = 0; step < m; step++) {
                        int best = -1;
                        uint16_t best_h = 0u;
                        uint16_t min_rdy = 0xFFFFu;
                        for (int a = 0; a < m; a++) {
                            if (scheduled & (1u << a)) continue;
                            if ((pred_mask[a] & ~scheduled) != 0u) continue;
                            if (ready_cyc[a] < min_rdy) min_rdy = ready_cyc[a];
                            if (ready_cyc[a] <= cur_cyc) {
                                if (best < 0 || height[a] > best_h) {
                                    best = a; best_h = height[a];
                                }
                            }
                        }
                        if (best < 0) {
                            cur_cyc = min_rdy;
                            for (int a = 0; a < m; a++) {
                                if (scheduled & (1u << a)) continue;
                                if ((pred_mask[a] & ~scheduled) != 0u) continue;
                                if (ready_cyc[a] <= cur_cyc) {
                                    if (best < 0 || height[a] > best_h) {
                                        best = a; best_h = height[a];
                                    }
                                }
                            }
                        }
                        order[step] = (uint8_t)best;
                        if (best != step) changed = true;
                        scheduled |= (1u << best);
                        uint32_t sm = succ_mask[best];
                        while (sm) {
                            int b = __ffs((int)sm) - 1;
                            sm &= (sm - 1u);
                            uint16_t elat = (raw_mask[best] & (1u << b)) ? winfo[best].latency : 1u;
                            uint16_t r = (uint16_t)(cur_cyc + elat);
                            if (r > ready_cyc[b]) ready_cyc[b] = r;
                        }
                        cur_cyc++;
                    }

                    if (changed) {
                        for (int step = 0; step < m; step++) {
                            IrOp op_out = wops[order[step]];
                            op_out.flags &= ~1u;
                            if (step == 0 && win_had_target) op_out.flags |= 1u;
                            ops[win_s + (uint32_t)step] = op_out;
                        }
                        for (uint32_t k = win_s + (uint32_t)m; k < win_e; k++) {
                            ops[k] = {IR_NOP, 0, 0, 0, 0, 0};
                        }
                    }
                }

                pos = (win_e > win_s) ? win_e : (win_s + 1u);
            }
        }
    }

    // Final leaf callee->caller renaming + callee-saved mask pruning after Stage 1-4
    if (opt_level >= 2u && fm.used_callee_mask != 0u) {
        static constexpr uint8_t CALLEE_GPRS_END[5] = {RBX, R12, R13, R14, R15};
        static constexpr uint8_t LEAF_FREE_CALLER[7] = {R8, R9, R10, R11, RSI, RDI, RDX};
        uint16_t live_used = 0u;
        bool has_asm = false;
        bool any_call_or_rep = false;
        for (uint32_t i = 3u; i < n; i++) {
            uint8_t op = ops[i].op;
            if (op == IR_NOP || op == IR_LEAVE || op == IR_RET) continue;
            if (op == IR_CALL_SYM) { any_call_or_rep = true; continue; }
            if (op == IR_CALL_R64) { any_call_or_rep = true; live_used |= (uint16_t)(1u << (ops[i].r1 & 15u)); continue; }
            if (op == IR_REP_MOVSB || op == IR_REP_STOSB) { any_call_or_rep = true; live_used |= op_touched_gprs(ops[i]); continue; }
            if (op == IR_INLINE_ASM || op == IR_RAW_BYTES) { has_asm = true; break; }
            live_used |= op_touched_gprs(ops[i]);
        }
        if (!has_asm) {
            // In true leaf functions (including post-inline leaves like ZSTD_hashPtr!),
            // rename used callee-saved regs to completely unused caller-saved regs to eliminate
            // prologue/epilogue callee-save memory spills & reloads!
            if (!any_call_or_rep) {
                uint8_t remap[16];
                for (int r = 0; r < 16; r++) remap[r] = (uint8_t)r;
                bool did_remap = false;
                for (int b = 0; b < 5; b++) {
                    uint8_t cr = CALLEE_GPRS_END[b];
                    if (!(live_used & (1u << cr))) continue;
                    for (int f = 0; f < 7; f++) {
                        uint8_t fr = LEAF_FREE_CALLER[f];
                        if ((live_used & (1u << fr)) == 0u) {
                            remap[cr] = fr;
                            live_used &= (uint16_t)~(1u << cr);
                            live_used |= (uint16_t)(1u << fr);
                            did_remap = true;
                            break;
                        }
                    }
                }
                if (did_remap) {
                    for (uint32_t i = 3u; i < n; i++) {
                        IrOp& o = ops[i];
                        uint8_t op = o.op;
                        if (op == IR_NOP || op == IR_JMP || op == IR_JCC || op == IR_RET ||
                            op == IR_LEAVE || op == IR_CQO || op == IR_CDQ ||
                            op == IR_PROLOGUE_SUB_RSP || op == IR_ASM_BARRIER || op == IR_CLABEL ||
                            op == IR_MOVSD_RR || op == IR_MOVSS_RR ||
                            op == IR_ADDSD || op == IR_SUBSD || op == IR_MULSD || op == IR_DIVSD ||
                            op == IR_ADDSS || op == IR_SUBSS || op == IR_MULSS || op == IR_DIVSS ||
                            op == IR_UCOMISD || op == IR_UCOMISS || op == IR_PXOR_XX ||
                            op == IR_CVTSS2SD || op == IR_CVTSD2SS ||
                            op == IR_VZERO || op == IR_VADD_I8 || op == IR_VSUB_I8 ||
                            op == IR_VADD_I32 || op == IR_VSUB_I32 || op == IR_VMUL_I32 ||
                            op == IR_VAND_128 || op == IR_VOR_128 || op == IR_VXOR_128 ||
                            op == IR_VADD_F32 || op == IR_VSUB_F32 || op == IR_VMUL_F32 ||
                            op == IR_VADD_F64 || op == IR_VSUB_F64 || op == IR_VMUL_F64) {
                            continue;
                        }
                        if (op == IR_SETCC || op == IR_MOVSD_XM || op == IR_MOVSS_XM ||
                            op == IR_MOVQ_XR || op == IR_MOVD_XR ||
                            op == IR_CVTSI2SD64 || op == IR_CVTSI2SS64 ||
                            op == IR_VLD128 || op == IR_VDUP8 || op == IR_VDUP32) {
                            o.r2 = remap[o.r2 & 15u];
                        } else if (op == IR_PUSH || op == IR_POP ||
                                   op == IR_MOV_RI64 || op == IR_MOV_RI32 ||
                                   op == IR_LEA_RIP_RELOC || op == IR_MOV_RIP_GOT || op == IR_MOV_SYM_32S ||
                                   op == IR_ADD_RI64 || op == IR_OR_RI64 || op == IR_AND_RI64 ||
                                   op == IR_SUB_RI64 || op == IR_XOR_RI64 || op == IR_CMP_RI64 ||
                                   op == IR_ADD_RI32 || op == IR_OR_RI32 || op == IR_AND_RI32 ||
                                   op == IR_SUB_RI32 || op == IR_XOR_RI32 || op == IR_CMP_RI32 ||
                                   op == IR_IDIV64 || op == IR_DIV64 || op == IR_MUL64 ||
                                   op == IR_IDIV32 || op == IR_DIV32 ||
                                   op == IR_NEG64 || op == IR_NOT64 || op == IR_NEG32 || op == IR_NOT32 ||
                                   op == IR_SHL_CL64 || op == IR_SHR_CL64 || op == IR_SAR_CL64 ||
                                   op == IR_SHL_CL32 || op == IR_SHR_CL32 || op == IR_SAR_CL32 ||
                                   op == IR_SHL_I64 || op == IR_SHR_I64 || op == IR_SAR_I64 ||
                                   op == IR_BSWAP32 || op == IR_BSWAP64 ||
                                   op == IR_MOVSD_MX || op == IR_MOVSS_MX ||
                                   op == IR_MOVQ_RX || op == IR_MOVD_RX ||
                                   op == IR_CVTTSD2SI64 || op == IR_CVTTSS2SI64 ||
                                   op == IR_VST128 || op == IR_VHADD_I32) {
                            o.r1 = remap[o.r1 & 15u];
                        } else {
                            o.r1 = remap[o.r1 & 15u];
                            o.r2 = remap[o.r2 & 15u];
                        }
                    }
                }
            }
            uint8_t nm = 0u;
            for (int b = 0; b < 5; b++) {
                if ((fm.used_callee_mask & (1u << b)) && (live_used & (1u << CALLEE_GPRS_END[b])))
                    nm |= (uint8_t)(1u << b);
            }
            fm.used_callee_mask = nm;
        }
    }
}

// ============================================================
// STAGE -1 (-O2+): GPU-Parallel Constant-Size memcpy/memset Intrinsic Lowering
// Lowers memcpy(dst, src, 1/2/4/8/16) and memset(dst, 0, 1/2/4/8/16) directly
// to inline unaligned load/store or 128-bit NEON/SSE ops (zero libc PLT call!).
// ============================================================
__device__ __forceinline__ constexpr uint64_t opt_fnv1a_cstr(const char* s) {
    uint64_t h = 14695981039346656037ULL;
    while (*s) { h ^= (uint64_t)(unsigned char)(*s++); h *= 1099511628211ULL; }
    return h;
}

__device__ __forceinline__ bool trace_const_reg_back(
    const IrOp* ops, uint32_t call_idx, uint8_t target_reg, uint64_t& out_val)
{
    uint8_t cur_reg = target_reg & 15u;
    uint32_t lo = (call_idx > 24u) ? (call_idx - 24u) : 0u;
    for (int32_t k = (int32_t)call_idx - 1; k >= (int32_t)lo; k--) {
        const IrOp& o = ops[k];
        uint8_t op = o.op;
        if (op == IR_NOP) continue;
        if (op == IR_JMP || op == IR_JCC || op == IR_CALL_SYM || op == IR_CALL_R64 ||
            op == IR_RET || op == IR_LEAVE || op == IR_PROLOGUE_SUB_RSP ||
            op == IR_INLINE_ASM || op == IR_ASM_BARRIER || op == IR_CLABEL || op == IR_RAW_BYTES)
            return false;
        uint16_t wg = op_written_gprs(o);
        if ((wg & (1u << cur_reg)) == 0u) continue;
        if ((op == IR_MOV_RI32 || op == IR_MOV_RI64) && (o.r1 & 15u) == cur_reg) {
            out_val = (op == IR_MOV_RI32) ? (uint64_t)(uint32_t)o.imm : o.imm;
            return true;
        }
        if ((op == IR_MOV_RR64 || op == IR_MOV_RR32 || op == IR_MOVSXD_RR) && (o.r1 & 15u) == cur_reg) {
            cur_reg = o.r2 & 15u;
            continue;
        }
        if ((op == IR_XOR_RR32 || op == IR_XOR_RR64) && (o.r1 & 15u) == cur_reg && (o.r2 & 15u) == cur_reg) {
            out_val = 0ULL;
            return true;
        }
        return false;
    }
    return false;
}

__global__ void k_arch_d_lower_mem_intrinsics(
    const FuncJob* __restrict__ d_jobs,
    const TuEnv* __restrict__ d_envs,
    uint32_t num_jobs,
    IrOp* __restrict__ d_ir_arena,
    IrFuncMeta* __restrict__ d_meta,
    uint32_t* __restrict__ d_ir_bump,
    uint32_t ir_arena_cap,
    uint32_t* __restrict__ d_o2n)
{
    uint32_t jid = blockIdx.x * blockDim.x + threadIdx.x;
    if (jid >= num_jobs) return;

    const IrFuncMeta fm = d_meta[jid];
    const uint32_t n = fm.ir_len;
    if (n < 5u || n > 32768u || d_o2n == nullptr) return;
    const IrOp* ops = d_ir_arena + fm.ir_off;
    const TuEnv& env = d_envs[d_jobs[jid].tu_id];
    const uint32_t nsyms = env.num_syms;

    static constexpr uint64_t H_MEMCPY = opt_fnv1a_cstr("memcpy");
    static constexpr uint64_t H_MEMSET = opt_fnv1a_cstr("memset");

    uint32_t matches = 0u;
    uint32_t extra_ops = 0u;
    for (uint32_t i = 3u; i < n; i++) {
        if (ops[i].op == IR_REP_MOVSB) {
            uint64_t sz = 0;
            bool dead_after =
                (i + 3u < n &&
                 ops[i + 1u].op == IR_POP && (ops[i + 1u].r1 & 15u) == RCX &&
                 ops[i + 2u].op == IR_POP && (ops[i + 2u].r1 & 15u) == RSI &&
                 ops[i + 3u].op == IR_POP && (ops[i + 3u].r1 & 15u) == RDI) ||
                (i + 2u < n &&
                 ops[i + 1u].op == IR_MOV_RM64 && (ops[i + 1u].r1 & 15u) == RAX &&
                 ops[i + 2u].op == IR_LEAVE);
            if (dead_after && trace_const_reg_back(ops, i, RCX, sz) && sz >= 1u && sz <= 32u) {
                matches++;
                extra_ops += 12u;
            }
            continue;
        }
        if (ops[i].op != IR_CALL_SYM) continue;
        uint32_t sid = (uint32_t)ops[i].imm;
        if (sid >= nsyms) continue;
        uint64_t nh = env.syms[sid].name_hash;
        uint32_t nl = env.syms[sid].name_len;
        if (nl == 6u && nh == H_MEMCPY) {
            uint64_t sz = 0;
            if (trace_const_reg_back(ops, i, RDX, sz) &&
                (sz == 1 || sz == 2 || sz == 4 || sz == 8 || sz == 16 || sz == 24 || sz == 32)) {
                matches++;
                extra_ops += 6u;
            }
        } else if (nl == 6u && nh == H_MEMSET) {
            uint64_t sz = 0, val = 1;
            if (trace_const_reg_back(ops, i, RDX, sz) &&
                trace_const_reg_back(ops, i, RSI, val) && val == 0 &&
                (sz == 1 || sz == 2 || sz == 4 || sz == 8 || sz == 16 || sz == 24 || sz == 32)) {
                matches++;
                extra_ops += 6u;
            }
        }
    }
    if (matches == 0u) return;

    uint32_t new_cap = n + extra_ops + 4u;
    uint32_t new_off = atomicAdd(d_ir_bump, new_cap);
    if (new_off + new_cap > ir_arena_cap) return;
    IrOp* nops = d_ir_arena + new_off;

    uint32_t* old_to_new = d_o2n + fm.ir_off;
    uint32_t w = 0u;

    for (uint32_t i = 0u; i < n; i++) {
        old_to_new[i] = w;
        const IrOp& o = ops[i];
        if (o.op == IR_REP_MOVSB) {
            uint64_t sz = 0;
            bool dead_after =
                (i + 3u < n &&
                 ops[i + 1u].op == IR_POP && (ops[i + 1u].r1 & 15u) == RCX &&
                 ops[i + 2u].op == IR_POP && (ops[i + 2u].r1 & 15u) == RSI &&
                 ops[i + 3u].op == IR_POP && (ops[i + 3u].r1 & 15u) == RDI) ||
                (i + 2u < n &&
                 ops[i + 1u].op == IR_MOV_RM64 && (ops[i + 1u].r1 & 15u) == RAX &&
                 ops[i + 2u].op == IR_LEAVE);
            if (dead_after && trace_const_reg_back(ops, i, RCX, sz) && sz >= 1u && sz <= 32u) {
                uint32_t off = 0u;
                while (off + 8u <= (uint32_t)sz) {
                    nops[w++] = {IR_MOV_RM64, RCX, RSI, 0, 0, (uint64_t)off};
                    nops[w++] = {IR_MOV_MR64, RDI, RCX, 0, 0, (uint64_t)off};
                    off += 8u;
                }
                if (off + 4u <= (uint32_t)sz) {
                    nops[w++] = {IR_MOV_RM32, RCX, RSI, 0, 0, (uint64_t)off};
                    nops[w++] = {IR_MOV_MR32, RDI, RCX, 0, 0, (uint64_t)off};
                    off += 4u;
                }
                if (off + 2u <= (uint32_t)sz) {
                    nops[w++] = {IR_MOVZX_RM16, RCX, RSI, 0, 0, (uint64_t)off};
                    nops[w++] = {IR_MOV_MR16, RDI, RCX, 0, 0, (uint64_t)off};
                    off += 2u;
                }
                if (off + 1u <= (uint32_t)sz) {
                    nops[w++] = {IR_MOVZX_RM8, RCX, RSI, 0, 0, (uint64_t)off};
                    nops[w++] = {IR_MOV_MR8, RDI, RCX, 0, 0, (uint64_t)off};
                    off += 1u;
                }
                continue;
            }
        }
        if (o.op == IR_CALL_SYM) {
            uint32_t sid = (uint32_t)o.imm;
            if (sid < nsyms) {
                uint64_t nh = env.syms[sid].name_hash;
                uint32_t nl = env.syms[sid].name_len;
                uint64_t sz = 0, val = 1;
                if (nl == 6u && nh == H_MEMCPY && trace_const_reg_back(ops, i, RDX, sz)) {
                    if (sz == 1) {
                        nops[w++] = {IR_MOVZX_RM8, RAX, RSI, 0, 0, 0};
                        nops[w++] = {IR_MOV_MR8, RDI, RAX, 0, 0, 0};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 2) {
                        nops[w++] = {IR_MOVZX_RM16, RAX, RSI, 0, 0, 0};
                        nops[w++] = {IR_MOV_MR16, RDI, RAX, 0, 0, 0};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 4) {
                        nops[w++] = {IR_MOV_RM32, RAX, RSI, 0, 0, 0};
                        nops[w++] = {IR_MOV_MR32, RDI, RAX, 0, 0, 0};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 8) {
                        nops[w++] = {IR_MOV_RM64, RAX, RSI, 0, 0, 0};
                        nops[w++] = {IR_MOV_MR64, RDI, RAX, 0, 0, 0};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 16) {
                        nops[w++] = {IR_VLD128, 0u, RSI, 0, 0, 0};
                        nops[w++] = {IR_VST128, RDI, 0u, 0, 0, 0};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 24) {
                        nops[w++] = {IR_VLD128, 0u, RSI, 0, 0, 0};
                        nops[w++] = {IR_VST128, RDI, 0u, 0, 0, 0};
                        nops[w++] = {IR_MOV_RM64, RAX, RSI, 0, 0, 16};
                        nops[w++] = {IR_MOV_MR64, RDI, RAX, 0, 0, 16};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 32) {
                        nops[w++] = {IR_VLD128, 0u, RSI, 0, 0, 0};
                        nops[w++] = {IR_VST128, RDI, 0u, 0, 0, 0};
                        nops[w++] = {IR_VLD128, 0u, RSI, 0, 0, 16};
                        nops[w++] = {IR_VST128, RDI, 0u, 0, 0, 16};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    }
                } else if (nl == 6u && nh == H_MEMSET &&
                           trace_const_reg_back(ops, i, RDX, sz) &&
                           trace_const_reg_back(ops, i, RSI, val) && val == 0) {
                    if (sz == 1) {
                        nops[w++] = {IR_MOV_RI32, RAX, 0, 0, 0, 0};
                        nops[w++] = {IR_MOV_MR8, RDI, RAX, 0, 0, 0};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 2) {
                        nops[w++] = {IR_MOV_RI32, RAX, 0, 0, 0, 0};
                        nops[w++] = {IR_MOV_MR16, RDI, RAX, 0, 0, 0};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 4) {
                        nops[w++] = {IR_MOV_RI32, RAX, 0, 0, 0, 0};
                        nops[w++] = {IR_MOV_MR32, RDI, RAX, 0, 0, 0};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 8) {
                        nops[w++] = {IR_MOV_RI64, RAX, 0, 0, 0, 0};
                        nops[w++] = {IR_MOV_MR64, RDI, RAX, 0, 0, 0};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 16) {
                        nops[w++] = {IR_VZERO, 0u, 0, 0, 0, 0};
                        nops[w++] = {IR_VST128, RDI, 0u, 0, 0, 0};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 24) {
                        nops[w++] = {IR_VZERO, 0u, 0, 0, 0, 0};
                        nops[w++] = {IR_VST128, RDI, 0u, 0, 0, 0};
                        nops[w++] = {IR_MOV_RI64, RAX, 0, 0, 0, 0};
                        nops[w++] = {IR_MOV_MR64, RDI, RAX, 0, 0, 16};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    } else if (sz == 32) {
                        nops[w++] = {IR_VZERO, 0u, 0, 0, 0, 0};
                        nops[w++] = {IR_VST128, RDI, 0u, 0, 0, 0};
                        nops[w++] = {IR_VST128, RDI, 0u, 0, 0, 16};
                        nops[w++] = {IR_MOV_RR64, RAX, RDI, 0, 0, 0};
                        continue;
                    }
                }
            }
        }
        nops[w++] = o;
    }
    uint32_t end_w = w;
    for (uint32_t i = 0u; i < n; i++) {
        if (is_branch_target_op(ops[i].op)) {
            uint32_t nw = old_to_new[i];
            uint32_t ot = (uint32_t)ops[i].imm;
            if (ot <= n) nops[nw].imm = (uint64_t)((ot == n) ? end_w : old_to_new[ot]);
        }
    }
    d_meta[jid].ir_off = new_off;
    d_meta[jid].ir_len = w;
}

// ============================================================
// STAGE -0.5 / POST-INLINE CLEANUP (-O2+):
//   A. Dead `rsp` call-alignment wrapper elimination
//   B. Intra-block `IR_LEA RBP` folding + copy propagation + [RBP,-off] store-to-load forwarding
//   C. Backward intra-block dead register-def elimination (local DCE)
//   D. Dead non-escaped [RBP,-off] store elimination
//   E. `used_callee_mask` pruning + in-place IR_NOP compaction
// ============================================================
__device__ __forceinline__ uint16_t op_read_gprs_exact(const IrOp& o) {
    uint8_t op = o.op;
    uint16_t b1 = (uint16_t)(1u << (o.r1 & 15u));
    uint16_t b2 = (uint16_t)(1u << (o.r2 & 15u));
    switch (op) {
        case IR_NOP:
        case IR_MOV_RI64: case IR_MOV_RI32:
        case IR_LEA_RIP_RELOC: case IR_MOV_RIP_GOT: case IR_MOV_SYM_32S:
        case IR_VZERO:
            return 0u;
        case IR_MOV_RR64: case IR_MOV_RR32:
        case IR_MOVSX_RR8: case IR_MOVZX_RR8:
        case IR_MOVSX_RR16: case IR_MOVZX_RR16: case IR_MOVSXD_RR:
        case IR_LEA:
        case IR_MOV_RM64: case IR_MOV_RM32: case IR_MOVSXD_RM:
        case IR_MOVSX_RM16: case IR_MOVZX_RM16:
        case IR_MOVSX_RM8: case IR_MOVZX_RM8:
        case IR_MOVSD_XM: case IR_MOVSS_XM:
        case IR_MOVQ_XR: case IR_MOVD_XR:
        case IR_CVTSI2SD64: case IR_CVTSI2SS64:
        case IR_VLD128: case IR_VDUP8: case IR_VDUP32:
        case IR_IMUL_RRI64:
        case IR_BSR32: case IR_BSR64: case IR_BSF32: case IR_BSF64:
        case IR_POPCNT32: case IR_POPCNT64:
            return b2;
        case IR_MOV_MR64: case IR_MOV_MR32: case IR_MOV_MR16: case IR_MOV_MR8:
            return (uint16_t)(b1 | b2);
        case IR_MOVSD_MX: case IR_MOVSS_MX: case IR_VST128:
            return b1;
        case IR_MOVQ_RX: case IR_MOVD_RX: case IR_CVTTSD2SI64: case IR_CVTTSS2SI64:
        case IR_VHADD_I32:
            return 0u;
        case IR_SW_JUMPTABLE:
            return b1;
        case IR_SW_JT_DEFAULT: case IR_SW_JT_ENTRY:
        case IR_SETCC:
            return 0u;
        case IR_POP:
            return (uint16_t)(1u << RSP);
        case IR_XOR_RR32: case IR_XOR_RR64:
        case IR_SUB_RR32: case IR_SUB_RR64:
            return ((o.r1 & 15u) == (o.r2 & 15u)) ? 0u : (uint16_t)(b1 | b2);
        default:
            return op_touched_gprs(o);
    }
}

__device__ __forceinline__ bool is_rbp_mem_load_or_lea(uint8_t op) {
    return op == IR_MOV_RM64 || op == IR_MOV_RM32 || op == IR_MOVSXD_RM ||
           op == IR_MOVSX_RM16 || op == IR_MOVZX_RM16 ||
           op == IR_MOVSX_RM8 || op == IR_MOVZX_RM8 ||
           op == IR_MOVSD_XM || op == IR_MOVSS_XM || op == IR_LEA;
}

__device__ __forceinline__ bool is_rbp_mem_store(uint8_t op) {
    return op == IR_MOV_MR64 || op == IR_MOV_MR32 || op == IR_MOV_MR16 || op == IR_MOV_MR8 ||
           op == IR_MOVSD_MX || op == IR_MOVSS_MX;
}

__device__ __forceinline__ uint8_t rbp_mem_op_size(uint8_t op) {
    switch (op) {
        case IR_MOV_MR8:  case IR_MOVSX_RM8:  case IR_MOVZX_RM8:  return 1u;
        case IR_MOV_MR16: case IR_MOVSX_RM16: case IR_MOVZX_RM16: return 2u;
        case IR_MOV_MR32: case IR_MOV_RM32:   case IR_MOVSXD_RM:  case IR_MOVSS_XM: case IR_MOVSS_MX: return 4u;
        case IR_MOV_MR64: case IR_MOV_RM64:   case IR_MOVSD_XM:   case IR_MOVSD_MX: return 8u;
        default: return 0u;
    }
}

__global__ void k_arch_d_cleanup_ir(
    uint32_t num_jobs,
    IrOp* __restrict__ d_ir_arena,
    IrFuncMeta* __restrict__ d_meta,
    uint32_t* __restrict__ d_o2n,
    bool lower_push_pop = false,
    uint8_t* __restrict__ d_lowered_flag = nullptr,
    const uint8_t* __restrict__ d_filter_flag = nullptr)
{
    uint32_t jid = blockIdx.x * blockDim.x + threadIdx.x;
    if (jid >= num_jobs) return;
    if (d_filter_flag && d_filter_flag[jid] == 0u) return;

    IrFuncMeta& fm = d_meta[jid];
    uint32_t n = fm.ir_len;
    if (n < 5u || n > 65536u) return;
    IrOp* ops = d_ir_arena + fm.ir_off;
    if (ops[0].op != IR_PUSH || ops[1].op != IR_MOV_RR64 || ops[2].op != IR_PROLOGUE_SUB_RSP)
        return;

    // Mark branch targets in ops[i].flags bit 0 & single-pred bit 2 (supports up to 65536 IR ops with 0 stack RAM!)
    for (uint32_t i = 0u; i < n; i++) ops[i].flags &= ~5u;
    for (uint32_t i = 0u; i < n; i++) {
        if (is_branch_target_op(ops[i].op) && ops[i].imm < n) {
            uint32_t t = (uint32_t)ops[i].imm;
            if ((ops[t].flags & 1u) == 0u) ops[t].flags |= 5u;
            else ops[t].flags &= ~4u;
        }
    }
    auto is_tgt = [&](uint32_t t) -> bool { return (t < n) && ((ops[t].flags & 1u) != 0u); };

    // Pass A-1 (Wave 36): Strip unused IR_CLABEL markers in functions with zero inline asm/raw bytes.
    // Normal C `goto` jumps are already resolved IR_JMP ops targeting the IR index directly;
    // IR_CLABEL is only referenced symbolically by `asm goto` inside IR_INLINE_ASM.
    // Turning dead IR_CLABEL into IR_NOP preserves branch-target flags and unlocks CFG-DCE,
    // Pass F unreachable-block pruning, Pass L LICM, loop rotation, inlining, and ARM64 ext-reg.
    {
        bool clbl_has_asm = false;
        for (uint32_t i = 3u; i < n; i++) {
            if (ops[i].op == IR_INLINE_ASM || ops[i].op == IR_RAW_BYTES) { clbl_has_asm = true; break; }
        }
        if (!clbl_has_asm) {
            for (uint32_t i = 3u; i < n; i++) {
                if (ops[i].op == IR_CLABEL) ops[i].op = IR_NOP;
            }
        }
    }

    // Pass A0: Whole-function dead `rsp` alignment wrapper elimination for pure leaf functions
    // (0 calls, 0 inline asm/raw bytes, RSP only touched by balanced push/pop or alignment wrappers)
    bool leaf_rsp_clean = true;
    int32_t wrap_push_depth = 0;
    for (uint32_t i = 3u; i < n; i++) {
        const IrOp& o = ops[i];
        uint8_t op = o.op;
        if (op == IR_NOP || op == IR_LEAVE || op == IR_RET) continue;
        if (op == IR_CALL_SYM || op == IR_CALL_R64 || op == IR_INLINE_ASM || op == IR_RAW_BYTES ||
            op == IR_PROLOGUE_SUB_RSP) {
            leaf_rsp_clean = false; break;
        }
        if (is_tgt(i)) wrap_push_depth = 0;
        if (op == IR_PUSH) { wrap_push_depth++; continue; }
        if (op == IR_POP)  { wrap_push_depth--; if (wrap_push_depth < 0) { leaf_rsp_clean = false; break; } continue; }
        if ((op_touched_gprs(o) & (1u << RSP)) != 0u) {
            bool is_wrap =
                (op == IR_MOV_RR64 && (o.r1 & 15u) == R11 && (o.r2 & 15u) == RSP) ||
                (op == IR_SUB_RI64 && (o.r1 & 15u) == RSP && o.imm == 16ULL) ||
                (op == IR_AND_RI64 && (o.r1 & 15u) == RSP && o.imm == 0xFFFFFFFFFFFFFFF0ULL) ||
                (op == IR_MOV_MR64 && (o.r1 & 15u) == RSP && (o.r2 & 15u) == R11 && o.imm == 0ULL) ||
                (op == IR_MOV_RM64 && (o.r1 & 15u) == RSP && (o.r2 & 15u) == RSP && o.imm == 0ULL && wrap_push_depth == 0);
            if (!is_wrap) { leaf_rsp_clean = false; break; }
        }
    }
    if (leaf_rsp_clean) {
        for (uint32_t i = 3u; i < n; i++) {
            IrOp& o = ops[i];
            uint8_t op = o.op;
            if ((op == IR_MOV_RR64 && (o.r1 & 15u) == R11 && (o.r2 & 15u) == RSP) ||
                (op == IR_SUB_RI64 && (o.r1 & 15u) == RSP && o.imm == 16ULL) ||
                (op == IR_AND_RI64 && (o.r1 & 15u) == RSP && o.imm == 0xFFFFFFFFFFFFFFF0ULL) ||
                (op == IR_MOV_MR64 && (o.r1 & 15u) == RSP && (o.r2 & 15u) == R11 && o.imm == 0ULL) ||
                (op == IR_MOV_RM64 && (o.r1 & 15u) == RSP && (o.r2 & 15u) == RSP && o.imm == 0ULL)) {
                o.op = IR_NOP;
            }
        }
    }

    // Pass A0b: Non-leaf whole-function `rsp` alignment parity proof + call-wrapper elimination
    if (!leaf_rsp_clean) {
        bool func_rsp_clean = true;
        for (uint32_t i = 3u; i < n; i++) {
            const IrOp& o = ops[i];
            uint8_t op = o.op;
            if (op == IR_NOP || op == IR_LEAVE || op == IR_RET ||
                op == IR_CALL_SYM || op == IR_CALL_R64 || op == IR_PUSH || op == IR_POP)
                continue;
            if (op == IR_INLINE_ASM || op == IR_RAW_BYTES || op == IR_PROLOGUE_SUB_RSP) {
                func_rsp_clean = false; break;
            }
            if ((op_touched_gprs(o) & (1u << RSP)) != 0u) {
                bool is_ok =
                    (op == IR_MOV_RR64 && (o.r1 & 15u) == R11 && (o.r2 & 15u) == RSP) ||
                    (op == IR_SUB_RI64 && (o.r1 & 15u) == RSP && (o.imm & 7ULL) == 0ULL && o.imm != 0ULL) ||
                    (op == IR_ADD_RI64 && (o.r1 & 15u) == RSP && (o.imm & 7ULL) == 0ULL && o.imm != 0ULL) ||
                    (op == IR_AND_RI64 && (o.r1 & 15u) == RSP && o.imm == 0xFFFFFFFFFFFFFFF0ULL) ||
                    (is_rbp_mem_store(op) && (o.r1 & 15u) == RSP && (int32_t)(int64_t)o.imm >= 0) ||
                    (is_rbp_mem_load_or_lea(op) && op != IR_LEA && (o.r2 & 15u) == RSP &&
                     ((op == IR_MOVSD_XM || op == IR_MOVSS_XM) || (o.r1 & 15u) != RSP) && (int32_t)(int64_t)o.imm >= 0) ||
                    (op == IR_MOV_RM64 && (o.r1 & 15u) == RSP && (o.r2 & 15u) == RSP && o.imm == 0ULL);
                if (!is_ok) { func_rsp_clean = false; break; }
            }
        }
        if (func_rsp_clean) {
            for (uint32_t i = 0u; i < n; i++) ops[i].flags &= 0x35u;
            bool parity_ok = true;
            bool converged = false;
            for (int piter = 0; piter < 16 && parity_ok; piter++) {
                bool changed = false;
                int8_t par = 0;
                for (uint32_t i = 3u; i < n; i++) {
                    if (is_tgt(i)) {
                        if (ops[i].flags & 0x40u) {
                            int8_t tp = (int8_t)((ops[i].flags >> 7) & 1u);
                            if (par == -1) par = tp;
                            else if (par != tp) { parity_ok = false; break; }
                        } else if (par != -1) {
                            ops[i].flags |= (uint8_t)(0x40u | ((uint8_t)(par & 1) << 7));
                            changed = true;
                        }
                    }
                    if (par == -1) continue;
                    const IrOp& o = ops[i];
                    uint8_t op = o.op;
                    if (op == IR_NOP) continue;
                    if (op == IR_PUSH || op == IR_POP) { par ^= 1; continue; }
                    if ((op == IR_SUB_RI64 || op == IR_ADD_RI64) && (o.r1 & 15u) == RSP) {
                        if ((o.imm & 15ULL) == 8ULL) par ^= 1;
                        continue;
                    }
                    if (op == IR_RET || op == IR_LEAVE) { par = -1; continue; }
                    if (op == IR_JMP || op == IR_JCC || op == IR_SW_JT_DEFAULT || op == IR_SW_JT_ENTRY) {
                        uint32_t tgt = (uint32_t)o.imm;
                        if (tgt < n) {
                            if (ops[tgt].flags & 0x40u) {
                                int8_t tp = (int8_t)((ops[tgt].flags >> 7) & 1u);
                                if (tp != par) { parity_ok = false; break; }
                            } else {
                                ops[tgt].flags |= (uint8_t)(0x40u | ((uint8_t)(par & 1) << 7));
                                changed = true;
                            }
                        }
                        if (op == IR_JMP) par = -1;
                        else if ((op == IR_SW_JT_DEFAULT || op == IR_SW_JT_ENTRY) &&
                                 (i + 1u >= n || ops[i + 1u].op != IR_SW_JT_ENTRY)) par = -1;
                    }
                }
                if (!changed) { converged = true; break; }
            }
            if (parity_ok && converged) {
                bool stripped_any = false;
                int8_t par = 0;
                for (uint32_t i = 3u; i < n; i++) {
                    if (is_tgt(i)) {
                        if (ops[i].flags & 0x40u) par = (int8_t)((ops[i].flags >> 7) & 1u);
                        else par = -1;
                    }
                    if (par == -1) continue;
                    uint8_t op = ops[i].op;
                    if (op == IR_NOP) continue;
                    if (op == IR_PUSH || op == IR_POP) { par ^= 1; continue; }
                    if ((op == IR_SUB_RI64 || op == IR_ADD_RI64) && (ops[i].r1 & 15u) == RSP) {
                        if ((ops[i].imm & 15ULL) == 8ULL) par ^= 1;
                        continue;
                    }
                    if (op == IR_RET || op == IR_LEAVE || op == IR_JMP) { par = -1; continue; }
                    if (par == 0 && i + 5u < n &&
                        ops[i].op == IR_MOV_RR64 && (ops[i].r1 & 15u) == R11 && (ops[i].r2 & 15u) == RSP &&
                        ops[i + 1u].op == IR_SUB_RI64 && (ops[i + 1u].r1 & 15u) == RSP && ops[i + 1u].imm == 16ULL &&
                        ops[i + 2u].op == IR_AND_RI64 && (ops[i + 2u].r1 & 15u) == RSP && ops[i + 2u].imm == 0xFFFFFFFFFFFFFFF0ULL &&
                        ops[i + 3u].op == IR_MOV_MR64 && (ops[i + 3u].r1 & 15u) == RSP && (ops[i + 3u].r2 & 15u) == R11 && ops[i + 3u].imm == 0ULL &&
                        !is_tgt(i + 1u) && !is_tgt(i + 2u) && !is_tgt(i + 3u)) {
                        uint32_t hi = (i + 128u < n) ? (i + 128u) : n;
                        int64_t stk_adj = 0;
                        bool r11_redef = false;
                        for (uint32_t m = i + 4u; m < hi; m++) {
                            if (is_tgt(m)) break;
                            const IrOp& mo = ops[m];
                            uint8_t mop = mo.op;
                            if (mop == IR_NOP) continue;
                            if (mop == IR_MOV_RM64 && (mo.r1 & 15u) == RSP && (mo.r2 & 15u) == RSP && mo.imm == 0ULL) {
                                if (stk_adj == 0) {
                                    ops[i].op = IR_NOP;
                                    ops[i + 1u].op = IR_NOP;
                                    ops[i + 2u].op = IR_NOP;
                                    ops[i + 3u].op = IR_NOP;
                                    ops[m].op = IR_NOP;
                                    stripped_any = true;
                                    i = m;
                                }
                                break;
                            }
                            if (mop == IR_JMP || mop == IR_JCC || mop == IR_RET || mop == IR_LEAVE ||
                                mop == IR_PUSH || mop == IR_POP || mop == IR_INLINE_ASM || mop == IR_RAW_BYTES ||
                                mop == IR_PROLOGUE_SUB_RSP || (mo.flags & 0x30u) != 0u) break;
                            if (mop == IR_CALL_SYM || mop == IR_CALL_R64) {
                                if (mop == IR_CALL_R64 && (mo.r1 & 15u) == R11 && !r11_redef) break;
                                r11_redef = true;
                                continue;
                            }
                            if (!r11_redef && (op_read_gprs_exact(mo) & (1u << R11)) != 0u) break;
                            if (op_written_gprs(mo) & (1u << R11)) r11_redef = true;
                            if (mop == IR_SUB_RI64 && (mo.r1 & 15u) == RSP && (mo.imm & 15ULL) == 0ULL) {
                                stk_adj += (int64_t)mo.imm;
                                continue;
                            }
                            if (mop == IR_ADD_RI64 && (mo.r1 & 15u) == RSP && (mo.imm & 15ULL) == 0ULL) {
                                stk_adj -= (int64_t)mo.imm;
                                if (stk_adj < 0) break;
                                continue;
                            }
                            if (mop == IR_MOV_MR64 && (mo.r1 & 15u) == RSP && (int32_t)(int64_t)mo.imm >= 0) {
                                if (stk_adj <= 0 || (int64_t)(int32_t)(int64_t)mo.imm + 8 > stk_adj) break;
                                continue;
                            }
                            if ((op_touched_gprs(mo) & (1u << RSP)) != 0u) break;
                        }
                    }
                }
                if (stripped_any) {
                    ops[2].imm = (ops[2].imm + 15ULL) & ~15ULL;
                }
            }
            for (uint32_t i = 0u; i < n; i++) ops[i].flags &= 0x35u;
        }
    }

    // Pass A: Dead `rsp` call-alignment wrapper elimination (inside-out for nested inlined calls,
    // including multi-block inlined bodies like abs64()/hash3() AND scheduler-interleaved prologues!)
    for (int iter = 0; iter < 4; iter++) {
        bool removed_any = false;
        for (uint32_t k = 3u; k + 5u < n; k++) {
            if (ops[k].op == IR_MOV_RR64 && (ops[k].r1 & 15u) == R11 && (ops[k].r2 & 15u) == RSP) {
                // Find the remaining 3 prologue ops (SUB RSP,16; AND RSP,-16; MOV [RSP],R11),
                // allowing unrelated non-RSP / non-R11 instructions interleaved by the scheduler.
                uint32_t k1 = 0u, k2 = 0u, k3 = 0u;
                uint32_t p_hi = (k + 24u < n) ? (k + 24u) : n;
                for (uint32_t p = k + 1u; p < p_hi; p++) {
                    if (is_tgt(p)) break;
                    const IrOp& po = ops[p];
                    if (po.op == IR_NOP) continue;
                    if (is_barrier_or_cf(po.op) || (po.flags & 0x30u) != 0u) break;
                    if (k1 == 0u) {
                        if (po.op == IR_SUB_RI64 && (po.r1 & 15u) == RSP && po.imm == 16ULL) {
                            k1 = p; continue;
                        }
                    } else if (k2 == 0u) {
                        if (po.op == IR_AND_RI64 && (po.r1 & 15u) == RSP && po.imm == 0xFFFFFFFFFFFFFFF0ULL) {
                            k2 = p; continue;
                        }
                    } else {
                        if (po.op == IR_MOV_MR64 && (po.r1 & 15u) == RSP && (po.r2 & 15u) == R11 && po.imm == 0ULL) {
                            k3 = p; break;
                        }
                    }
                    if ((op_touched_gprs(po) & ((1u << RSP) | (1u << R11))) != 0u) break;
                }
                if (k3 == 0u) continue;
                uint32_t hi = (k3 + 512u < n) ? (k3 + 512u) : n;
                bool has_internal_cf = false;
                bool r11_redef = false;
                for (uint32_t m = k3 + 1u; m < hi; m++) {
                    if (is_tgt(m)) {
                        has_internal_cf = true;
                        r11_redef = false;
                    }
                    const IrOp& mo = ops[m];
                    if (mo.op == IR_NOP) continue;
                    if (mo.op == IR_MOV_RM64 && (mo.r1 & 15u) == RSP && (mo.r2 & 15u) == RSP && mo.imm == 0ULL) {
                        bool cfg_ok = true;
                        if (has_internal_cf) {
                            for (uint32_t j = k3 + 1u; j < m; j++) {
                                if (ops[j].op == IR_JMP || ops[j].op == IR_JCC) {
                                    uint32_t t = (uint32_t)ops[j].imm;
                                    if (t < k3 + 1u || t > m) { cfg_ok = false; break; }
                                }
                            }
                            if (cfg_ok) {
                                for (uint32_t j = 0u; j < n; j++) {
                                    if (j >= k3 + 1u && j < m) continue;
                                    if (ops[j].op == IR_JMP || ops[j].op == IR_JCC) {
                                        uint32_t t = (uint32_t)ops[j].imm;
                                        if (t > k && t <= m) { cfg_ok = false; break; }
                                    }
                                }
                            }
                        }
                        if (cfg_ok) {
                            ops[k].op  = IR_NOP;
                            ops[k1].op = IR_NOP;
                            ops[k2].op = IR_NOP;
                            ops[k3].op = IR_NOP;
                            ops[m].op  = IR_NOP;
                            removed_any = true;
                            k = m;
                        }
                        break;
                    }
                    if (mo.op == IR_JMP || mo.op == IR_JCC) {
                        has_internal_cf = true;
                        continue;
                    }
                    if (is_barrier_or_cf(mo.op)) break;
                    if ((mo.flags & 0x30u) != 0u) break;
                    if (op_touched_gprs(mo) & (1u << RSP)) break;
                    if (!r11_redef && (op_read_gprs_exact(mo) & (1u << R11)) != 0u) break;
                    if ((op_written_gprs(mo) & (1u << R11)) != 0u) r11_redef = true;
                }
            }
        }
        if (!removed_any) break;
    }

    // Passes B + C + D (2 iterations: iter 1 folds LEA & deletes dead arg/temp moves;
    // iter 2 propagates original arg regs across now-dead clobbers and prunes callee-saved uses!)
    static constexpr uint8_t CALLEE_GPRS[5] = {RBX, R12, R13, R14, R15};
    uint16_t leave_live = (uint16_t)((1u << RAX) | (1u << RDX) | (1u << RSP) | (1u << RBP));
    for (int b = 0; b < 5; b++) {
        if ((fm.used_callee_mask & (1u << b)) == 0u)
            leave_live |= (uint16_t)(1u << CALLEE_GPRS[b]);
    }
    auto run_local_dce = [&]() -> bool {
        bool changed = false;

        // First: fold 3-op `MOV tmp, rx; OP_RI tmp, imm; MOV rx, tmp` -> `OP_RI rx, imm; MOV tmp, rx`
        // (Unconditionally equivalent even if tmp or flags are live; DCE below deletes `MOV tmp, rx` if tmp is dead!)
        for (uint32_t i = 3u; i + 2u < n; i++) {
            uint8_t op1 = ops[i].op;
            if (op1 != IR_MOV_RR64 && op1 != IR_MOV_RR32) continue;
            uint8_t tmp = ops[i].r1 & 15u, rx = ops[i].r2 & 15u;
            if (tmp == rx || tmp == RSP || tmp == RBP || rx == RSP || rx == RBP) continue;
            uint32_t i2 = i + 1u;
            while (i2 < n && ops[i2].op == IR_NOP && !is_tgt(i2)) i2++;
            if (i2 >= n || is_tgt(i2)) continue;
            uint8_t op2 = ops[i2].op;
            bool ok2 = false;
            if (op1 == IR_MOV_RR64) {
                ok2 = (op2 == IR_ADD_RI64 || op2 == IR_SUB_RI64 || op2 == IR_AND_RI64 ||
                       op2 == IR_OR_RI64  || op2 == IR_XOR_RI64 || op2 == IR_SHL_I64  ||
                       op2 == IR_SHR_I64  || op2 == IR_SAR_I64) && ((ops[i2].r1 & 15u) == tmp);
            } else {
                ok2 = (op2 == IR_ADD_RI32 || op2 == IR_SUB_RI32 || op2 == IR_AND_RI32 ||
                       op2 == IR_OR_RI32  || op2 == IR_XOR_RI32) && ((ops[i2].r1 & 15u) == tmp);
            }
            if (!ok2) continue;
            uint32_t i3 = i2 + 1u;
            while (i3 < n && ops[i3].op == IR_NOP && !is_tgt(i3)) i3++;
            if (i3 >= n || is_tgt(i3)) continue;
            if (ops[i3].op == op1 && (ops[i3].r1 & 15u) == rx && (ops[i3].r2 & 15u) == tmp) {
                ops[i].op = IR_NOP;
                ops[i2].r1 = rx;
                ops[i3].r1 = tmp;
                ops[i3].r2 = rx;
                changed = true;
                i = i3;
            }
        }

        // Short-span PUSH src; ...; POP dst -> MOV dst, src (Case A: dst untouched; Case B: src unwritten)
        // Wave 14B: Supports balanced nested PUSH/POP pairs (e.g. PUSH RDI; PUSH RSI; PUSH RCX; ...; POP RCX; POP RSI; POP RDI)
        for (uint32_t i = 3u; i < n; i++) {
            if (ops[i].op != IR_PUSH) continue;
            uint8_t src = ops[i].r1 & 15u;
            if (src == RSP) continue;
            uint16_t used_m = 0u;
            uint16_t written_m = 0u;
            int32_t pop_j = -1;
            int32_t depth = 1;
            bool has_cf = false;
            uint32_t lim = (i + 96u < n) ? (i + 96u) : n;
            uint32_t max_br_tgt = 0u;
            for (uint32_t j = i + 1u; j < lim; j++) {
                uint8_t jop = ops[j].op;
                if (is_tgt(j)) {
                    // Allow internal single-pred diamond targets only when already inside a forward branch
                    if (!has_cf || (ops[j].flags & 4u) == 0u || j > max_br_tgt) break;
                }
                if (jop == IR_NOP) continue;
                if (jop == IR_PUSH) {
                    if (has_cf) break;
                    depth++;
                    used_m |= (uint16_t)(1u << (ops[j].r1 & 15u));
                    continue;
                }
                if (jop == IR_POP) {
                    depth--;
                    if (depth == 0) { pop_j = (int32_t)j; break; }
                    if (has_cf) break;
                    uint8_t pr = ops[j].r1 & 15u;
                    used_m |= (uint16_t)(1u << pr);
                    written_m |= (uint16_t)(1u << pr);
                    continue;
                }
                if (jop == IR_CALL_SYM || jop == IR_CALL_R64 ||
                    jop == IR_RET || jop == IR_LEAVE || jop == IR_UD2 ||
                    jop == IR_INLINE_ASM || jop == IR_RAW_BYTES || jop == IR_CLABEL ||
                    (ops[j].flags & 0x30u) != 0u) break;
                if (jop == IR_JMP || jop == IR_JCC) {
                    uint32_t bt = (uint32_t)ops[j].imm;
                    if (bt <= j || bt >= lim) break; // must jump strictly forward within window
                    if (bt > max_br_tgt) max_br_tgt = bt;
                    has_cf = true;
                    continue;
                }
                uint16_t rg = op_read_gprs_exact(ops[j]);
                uint16_t wg = op_written_gprs(ops[j]);
                if ((rg | wg) & (1u << RSP)) break;
                used_m |= (uint16_t)(rg | wg);
                written_m |= wg;
            }
            if (pop_j > 0 && (!has_cf || max_br_tgt <= (uint32_t)pop_j)) {
                uint8_t dst = ops[pop_j].r1 & 15u;
                if (dst != RSP && dst != RBP) {
                    if ((used_m & (1u << dst)) == 0u) {
                        // Case A: dst never read/written in between -> place MOV at PUSH
                        if (dst == src) {
                            ops[i].op = IR_NOP;
                        } else {
                            ops[i].op = IR_MOV_RR64;
                            ops[i].r1 = dst;
                            ops[i].r2 = src;
                            ops[i].imm = 0;
                        }
                        ops[pop_j].op = IR_NOP;
                        changed = true;
                    } else if ((written_m & (1u << src)) == 0u) {
                        // Case B: src never overwritten in between -> place MOV at POP
                        ops[i].op = IR_NOP;
                        if (dst == src) {
                            ops[pop_j].op = IR_NOP;
                        } else {
                            ops[pop_j].op = IR_MOV_RR64;
                            ops[pop_j].r1 = dst;
                            ops[pop_j].r2 = src;
                            ops[pop_j].imm = 0;
                        }
                        changed = true;
                    }
                }
            }
        }

        // Global CFG backward liveness DCE (Wave 14A: raised cap 512 -> 1024 BBs & allow IR_SW_JUMPTABLE!)
        static constexpr uint32_t DCE_MAX_BB = 1024u;
        bool can_cfg_dce = (n < 65536u);
        bool has_sw_jt = false;
        uint16_t bb_start[DCE_MAX_BB + 1u];
        uint32_t nbb = 0u;
        for (uint32_t i = 3u; i < n && can_cfg_dce; i++) {
            uint8_t op = ops[i].op;
            if (op == IR_CLABEL || op == IR_INLINE_ASM || op == IR_RAW_BYTES) {
                can_cfg_dce = false; break;
            }
            if (is_sw_jt_op(op)) has_sw_jt = true;
            bool starts = (i == 3u) || is_tgt(i);
            if (!starts && i > 3u) {
                uint8_t pop = ops[i - 1u].op;
                if (pop == IR_JMP || pop == IR_JCC || pop == IR_RET || pop == IR_UD2 || pop == IR_SW_JUMPTABLE)
                    starts = true;
            }
            if (starts) {
                if (nbb >= DCE_MAX_BB) { can_cfg_dce = false; break; }
                bb_start[nbb++] = (uint16_t)i;
            }
        }
        if (can_cfg_dce && nbb > 0u) {
            bb_start[nbb] = (uint16_t)n;
            auto find_bb = [&](uint32_t pos) -> int {
                int lo = 0, hi = (int)nbb - 1;
                while (lo <= hi) {
                    int mid = (lo + hi) >> 1;
                    if (bb_start[mid] == pos) return mid;
                    if (bb_start[mid] < pos) lo = mid + 1;
                    else hi = mid - 1;
                }
                return -1;
            };
            static constexpr uint16_t CALL_ARG_MASK =
                (uint16_t)((1u << RAX) | (1u << RCX) | (1u << RDX) | (1u << RSI) |
                           (1u << RDI) | (1u << R8)  | (1u << R9)  | (1u << RSP) | (1u << RBP));
            static constexpr uint16_t CALLER_CLOBBER_MASK =
                (uint16_t)((1u << RAX) | (1u << RCX) | (1u << RDX) | (1u << RSI) |
                           (1u << RDI) | (1u << R8)  | (1u << R9)  | (1u << R10) | (1u << R11));

            uint16_t bb_use[DCE_MAX_BB];
            uint16_t bb_def[DCE_MAX_BB];
            uint16_t bb_in[DCE_MAX_BB];
            uint16_t bb_out[DCE_MAX_BB];
            int16_t  bb_succ0[DCE_MAX_BB];
            int16_t  bb_succ1[DCE_MAX_BB];
            uint8_t  bb_term[DCE_MAX_BB]; // 0=fallthrough, 1=ret/leave, 2=ud2

            for (uint32_t b = 0u; b < nbb; b++) {
                uint32_t s = bb_start[b], e = bb_start[b + 1u];
                uint16_t u = 0u, d = 0u;
                uint8_t last_op = IR_NOP;
                uint32_t last_imm = 0u;
                for (uint32_t i = s; i < e; i++) {
                    const IrOp& o = ops[i];
                    uint8_t op = o.op;
                    if (op == IR_NOP) continue;
                    last_op = op;
                    last_imm = (uint32_t)o.imm;
                    uint16_t rg = 0u, wg = 0u;
                    if (op == IR_RET || op == IR_LEAVE) {
                        rg = leave_live; wg = 0xFFFFu;
                    } else if (op == IR_CALL_SYM) {
                        rg = CALL_ARG_MASK; wg = CALLER_CLOBBER_MASK;
                    } else if (op == IR_CALL_R64) {
                        rg = (uint16_t)(CALL_ARG_MASK | (1u << (o.r1 & 15u)));
                        wg = CALLER_CLOBBER_MASK;
                    } else if (op == IR_JMP || op == IR_JCC || op == IR_UD2) {
                        rg = 0u; wg = 0u;
                    } else if (op == IR_SETCC) {
                        rg = 0u; wg = (uint16_t)(1u << (o.r2 & 15u));
                    } else if (op == IR_ASM_BARRIER || op == IR_REP_MOVSB || op == IR_REP_STOSB || (o.flags & 0x30u) != 0u) {
                        rg = 0xFFFFu; wg = 0u;
                    } else {
                        rg = op_read_gprs_exact(o);
                        wg = op_written_gprs(o);
                    }
                    u |= (uint16_t)(rg & ~d);
                    d |= wg;
                }
                bb_use[b] = u;
                bb_def[b] = d;
                bb_in[b]  = u;
                bb_out[b] = 0u;
                bb_succ0[b] = -1;
                bb_succ1[b] = -1;
                bb_term[b]  = 0u;
                if (last_op == IR_RET) {
                    bb_term[b] = 1u;
                } else if (last_op == IR_UD2) {
                    bb_term[b] = 2u;
                } else if (last_op == IR_JMP) {
                    int tb = find_bb(last_imm);
                    if (tb >= 0) bb_succ0[b] = (int16_t)tb;
                    else bb_term[b] = 1u;
                } else if (last_op == IR_SW_JUMPTABLE) {
                    bb_succ0[b] = -2;
                } else if (last_op == IR_JCC) {
                    int tb = find_bb(last_imm);
                    bb_succ0[b] = (tb >= 0) ? (int16_t)tb : -2;
                    bb_succ1[b] = (b + 1u < nbb) ? (int16_t)(b + 1u) : -2;
                } else {
                    bb_succ0[b] = (b + 1u < nbb) ? (int16_t)(b + 1u) : -2;
                }
            }

            // BFS reachability from BB 0: eliminate unreachable basic blocks (skip when switch jump-table present)
            if (!has_sw_jt) {
                uint8_t bb_reach[DCE_MAX_BB];
                uint16_t bfs_q[DCE_MAX_BB];
                for (uint32_t b = 0u; b < nbb; b++) bb_reach[b] = 0u;
                uint32_t qh = 0u, qt = 0u;
                bb_reach[0] = 1u;
                bfs_q[qt++] = 0u;
                while (qh < qt) {
                    uint32_t cur = bfs_q[qh++];
                    int16_t s0 = bb_succ0[cur];
                    int16_t s1 = bb_succ1[cur];
                    if (s0 >= 0 && !bb_reach[s0]) { bb_reach[s0] = 1u; bfs_q[qt++] = (uint16_t)s0; }
                    if (s1 >= 0 && !bb_reach[s1]) { bb_reach[s1] = 1u; bfs_q[qt++] = (uint16_t)s1; }
                }
                for (uint32_t b = 0u; b < nbb; b++) {
                    if (bb_reach[b]) continue;
                    for (uint32_t i = bb_start[b]; i < bb_start[b + 1u]; i++) {
                        if (ops[i].op != IR_NOP) {
                            ops[i].op = IR_NOP;
                            changed = true;
                        }
                    }
                    bb_use[b] = 0u;
                    bb_def[b] = 0u;
                    bb_in[b]  = 0u;
                    bb_out[b] = 0u;
                    bb_succ0[b] = -1;
                    bb_succ1[b] = -1;
                    bb_term[b]  = 2u;
                }
            }

            for (int iter = 0; iter < 24; iter++) {
                bool any_chg = false;
                for (int b = (int)nbb - 1; b >= 0; b--) {
                    uint16_t out_v = 0u;
                    if (bb_term[b] == 1u) out_v = leave_live;
                    else if (bb_term[b] == 2u) out_v = 0u;
                    else {
                        if (bb_succ0[b] >= 0) out_v |= bb_in[bb_succ0[b]];
                        else if (bb_succ0[b] == -2) out_v |= 0xFFFFu;
                        if (bb_succ1[b] >= 0) out_v |= bb_in[bb_succ1[b]];
                        else if (bb_succ1[b] == -2) out_v |= 0xFFFFu;
                    }
                    uint16_t in_v = (uint16_t)(bb_use[b] | (out_v & ~bb_def[b]));
                    if (in_v != bb_in[b] || out_v != bb_out[b]) {
                        bb_in[b]  = in_v;
                        bb_out[b] = out_v;
                        any_chg = true;
                    }
                }
                if (!any_chg) break;
            }

            for (int b = (int)nbb - 1; b >= 0; b--) {
                uint16_t live_gpr = bb_out[b];
                bool flags_live = false;
                for (int32_t i = (int32_t)bb_start[b + 1u] - 1; i >= (int32_t)bb_start[b]; i--) {
                    IrOp& o = ops[i];
                    uint8_t op = o.op;
                    if (op == IR_NOP) continue;
                    if (op == IR_RET || op == IR_LEAVE) {
                        live_gpr = leave_live;
                        flags_live = false;
                        continue;
                    }
                    if (op == IR_JMP) {
                        flags_live = false;
                        continue;
                    }
                    if (op == IR_JCC) {
                        flags_live = true;
                        continue;
                    }
                    if (op == IR_CALL_SYM) {
                        live_gpr = (uint16_t)((live_gpr & ~CALLER_CLOBBER_MASK) | CALL_ARG_MASK);
                        flags_live = false;
                        continue;
                    }
                    if (op == IR_CALL_R64) {
                        live_gpr = (uint16_t)((live_gpr & ~CALLER_CLOBBER_MASK) | CALL_ARG_MASK | (1u << (o.r1 & 15u)));
                        flags_live = false;
                        continue;
                    }
                    if (op == IR_SETCC) {
                        uint8_t dst = o.r2 & 15u;
                        if (dst != RSP && dst != RBP && (live_gpr & (1u << dst)) == 0u) {
                            o.op = IR_NOP;
                            changed = true;
                            continue;
                        }
                        live_gpr &= (uint16_t)~(1u << dst);
                        flags_live = true;
                        continue;
                    }
                    if (is_barrier_or_cf(op) || (o.flags & 0x30u) != 0u) {
                        live_gpr = 0xFFFFu;
                        flags_live = true;
                        continue;
                    }
                    if ((op == IR_CMP_RR64 || op == IR_CMP_RR32 || op == IR_CMP_RI64 || op == IR_CMP_RI32 ||
                         op == IR_TEST_RR64 || op == IR_TEST_RR32) && !flags_live) {
                        o.op = IR_NOP;
                        changed = true;
                        continue;
                    }
                    bool is_pure_local_load =
                        (op == IR_MOV_RM64 || op == IR_MOV_RM32 || op == IR_MOVSXD_RM ||
                         op == IR_MOVZX_RM16 || op == IR_MOVSX_RM16 ||
                         op == IR_MOVZX_RM8 || op == IR_MOVSX_RM8) &&
                        (o.r2 & 15u) == RBP && (int32_t)(int64_t)o.imm < 0;
                    bool is_pure_def = (op == IR_MOV_RR64 || op == IR_MOV_RR32 ||
                                        op == IR_MOV_RI64 || op == IR_MOV_RI32 ||
                                        op == IR_LEA || op == IR_MOVZX_RR8 || op == IR_MOVSX_RR8 ||
                                        op == IR_MOVZX_RR16 || op == IR_MOVSX_RR16 || op == IR_MOVSXD_RR ||
                                        is_pure_local_load);
                    bool is_pure_alu =
                        (op == IR_ADD_RI64 || op == IR_SUB_RI64 || op == IR_AND_RI64 || op == IR_OR_RI64 || op == IR_XOR_RI64 ||
                         op == IR_ADD_RI32 || op == IR_SUB_RI32 || op == IR_AND_RI32 || op == IR_OR_RI32 || op == IR_XOR_RI32 ||
                         op == IR_ADD_RR64 || op == IR_SUB_RR64 || op == IR_AND_RR64 || op == IR_OR_RR64 || op == IR_XOR_RR64 ||
                         op == IR_ADD_RR32 || op == IR_SUB_RR32 || op == IR_AND_RR32 || op == IR_OR_RR32 || op == IR_XOR_RR32 ||
                         op == IR_SHL_I64  || op == IR_SHR_I64  || op == IR_SAR_I64  ||
                         op == IR_NEG64    || op == IR_NOT64    || op == IR_NEG32    || op == IR_NOT32 ||
                         op == IR_IMUL_RR64 || op == IR_IMUL_RRI64 || op == IR_IMUL_RR32);
                    if (is_pure_def || is_pure_alu) {
                        uint8_t dst = o.r1 & 15u;
                        bool clobbers_fl = is_pure_alu || ((op == IR_MOV_RI32 || op == IR_MOV_RI64) && o.imm == 0ULL);
                        if (dst != RSP && dst != RBP && (live_gpr & (1u << dst)) == 0u && !(clobbers_fl && flags_live)) {
                            o.op = IR_NOP;
                            changed = true;
                            continue;
                        }
                    }
                    uint16_t wg = op_written_gprs(o);
                    uint16_t rg = op_read_gprs_exact(o);
                    live_gpr = (uint16_t)((live_gpr & ~wg) | rg);
                    if (op == IR_CMP_RR64 || op == IR_CMP_RR32 || op == IR_CMP_RI64 || op == IR_CMP_RI32 ||
                        op == IR_TEST_RR64 || op == IR_TEST_RR32 || op == IR_UCOMISD || op == IR_UCOMISS)
                        flags_live = false;
                    else if (op == IR_ADD_RR64 || op == IR_SUB_RR64 || op == IR_AND_RR64 || op == IR_OR_RR64 || op == IR_XOR_RR64 ||
                             op == IR_ADD_RR32 || op == IR_SUB_RR32 || op == IR_AND_RR32 || op == IR_OR_RR32 || op == IR_XOR_RR32 ||
                             op == IR_ADD_RI64 || op == IR_SUB_RI64 || op == IR_AND_RI64 || op == IR_OR_RI64 || op == IR_XOR_RI64 ||
                             op == IR_ADD_RI32 || op == IR_SUB_RI32 || op == IR_AND_RI32 || op == IR_OR_RI32 || op == IR_XOR_RI32)
                        flags_live = false;
                }
            }
            return changed;
        }

        uint16_t live_gpr = 0xFFFFu;
        bool flags_live = true;
        for (int32_t i = (int32_t)n - 1; i >= 3; i--) {
            IrOp& o = ops[i];
            uint8_t op = o.op;
            if (op == IR_NOP) continue;
            if (op == IR_RET || op == IR_LEAVE) {
                live_gpr = leave_live;
                flags_live = false;
                continue;
            }
            if (op == IR_CALL_SYM) {
                static constexpr uint16_t FB_CALL_ARG_MASK =
                    (uint16_t)((1u << RAX) | (1u << RCX) | (1u << RDX) | (1u << RSI) |
                               (1u << RDI) | (1u << R8)  | (1u << R9)  | (1u << RSP) | (1u << RBP));
                static constexpr uint16_t FB_CALLER_CLOBBER_MASK =
                    (uint16_t)((1u << RAX) | (1u << RCX) | (1u << RDX) | (1u << RSI) |
                               (1u << RDI) | (1u << R8)  | (1u << R9)  | (1u << R10) | (1u << R11));
                live_gpr = (uint16_t)((live_gpr & ~FB_CALLER_CLOBBER_MASK) | FB_CALL_ARG_MASK);
                flags_live = false;
                continue;
            }
            if (op == IR_CALL_R64) {
                static constexpr uint16_t FB_CALL_ARG_MASK =
                    (uint16_t)((1u << RAX) | (1u << RCX) | (1u << RDX) | (1u << RSI) |
                               (1u << RDI) | (1u << R8)  | (1u << R9)  | (1u << RSP) | (1u << RBP));
                static constexpr uint16_t FB_CALLER_CLOBBER_MASK =
                    (uint16_t)((1u << RAX) | (1u << RCX) | (1u << RDX) | (1u << RSI) |
                               (1u << RDI) | (1u << R8)  | (1u << R9)  | (1u << R10) | (1u << R11));
                live_gpr = (uint16_t)((live_gpr & ~FB_CALLER_CLOBBER_MASK) | FB_CALL_ARG_MASK | (1u << (o.r1 & 15u)));
                flags_live = false;
                continue;
            }
            // Wave 14A/29: 1-hop target-block liveness peek on IR_JMP / IR_JCC in fallback DCE (>1024 BBs)
            if ((op == IR_JMP || op == IR_JCC) && o.imm < n) {
                uint16_t tu = 0u, td = 0u;
                uint16_t t_end = 0xFFFFu;
                bool t_fl = false, fl_resolved = false;
                uint32_t p = (uint32_t)o.imm;
                for (int st = 0; st < 24 && p < n; st++, p++) {
                    if (st > 0 && is_tgt(p)) break;
                    uint8_t pop = ops[p].op;
                    if (pop == IR_NOP) continue;
                    if (pop == IR_RET || pop == IR_LEAVE) { t_end = leave_live; fl_resolved = true; break; }
                    if (pop == IR_UD2) { t_end = 0u; fl_resolved = true; break; }
                    if (pop == IR_CALL_SYM) {
                        static constexpr uint16_t FBT_CALL_ARG =
                            (uint16_t)((1u << RAX) | (1u << RCX) | (1u << RDX) | (1u << RSI) |
                                       (1u << RDI) | (1u << R8)  | (1u << R9)  | (1u << RSP) | (1u << RBP));
                        static constexpr uint16_t FBT_CALL_CLOB =
                            (uint16_t)((1u << RAX) | (1u << RCX) | (1u << RDX) | (1u << RSI) |
                                       (1u << RDI) | (1u << R8)  | (1u << R9)  | (1u << R10) | (1u << R11));
                        tu |= (uint16_t)(FBT_CALL_ARG & ~td);
                        td |= FBT_CALL_CLOB;
                        fl_resolved = true;
                        break;
                    }
                    if (pop == IR_JCC || pop == IR_SETCC) {
                        if (!fl_resolved) { t_fl = true; fl_resolved = true; }
                        break;
                    }
                    if (is_barrier_or_cf(pop) || pop == IR_CALL_R64 || pop == IR_JMP ||
                        (ops[p].flags & 0x30u) != 0u) break;
                    if (!fl_resolved &&
                        (pop == IR_CMP_RR64 || pop == IR_CMP_RR32 || pop == IR_CMP_RI64 || pop == IR_CMP_RI32 ||
                         pop == IR_TEST_RR64 || pop == IR_TEST_RR32 || pop == IR_UCOMISD || pop == IR_UCOMISS ||
                         pop == IR_ADD_RR64 || pop == IR_SUB_RR64 || pop == IR_AND_RR64 || pop == IR_OR_RR64 || pop == IR_XOR_RR64 ||
                         pop == IR_ADD_RR32 || pop == IR_SUB_RR32 || pop == IR_AND_RR32 || pop == IR_OR_RR32 || pop == IR_XOR_RR32 ||
                         pop == IR_ADD_RI64 || pop == IR_SUB_RI64 || pop == IR_AND_RI64 || pop == IR_OR_RI64 || pop == IR_XOR_RI64 ||
                         pop == IR_ADD_RI32 || pop == IR_SUB_RI32 || pop == IR_AND_RI32 || pop == IR_OR_RI32 || pop == IR_XOR_RI32))
                        fl_resolved = true;
                    uint16_t prg = op_read_gprs_exact(ops[p]);
                    uint16_t pwg = op_written_gprs(ops[p]);
                    tu |= (uint16_t)(prg & ~td);
                    td |= pwg;
                }
                uint16_t tgt_in = (uint16_t)(tu | (t_end & ~td));
                if (op == IR_JMP) {
                    live_gpr = tgt_in;
                    flags_live = t_fl;
                } else {
                    live_gpr = (uint16_t)(live_gpr | tgt_in);
                    flags_live = true;
                }
                continue;
            }
            if (is_barrier_or_cf(op) || op == IR_SETCC || (o.flags & 0x30u) != 0u) {
                live_gpr = 0xFFFFu;
                flags_live = true;
                continue;
            }
            if ((op == IR_CMP_RR64 || op == IR_CMP_RR32 || op == IR_CMP_RI64 || op == IR_CMP_RI32 ||
                 op == IR_TEST_RR64 || op == IR_TEST_RR32) && !flags_live) {
                o.op = IR_NOP;
                changed = true;
                continue;
            }
            bool is_pure_local_load =
                (op == IR_MOV_RM64 || op == IR_MOV_RM32 || op == IR_MOVSXD_RM ||
                 op == IR_MOVZX_RM16 || op == IR_MOVSX_RM16 ||
                 op == IR_MOVZX_RM8 || op == IR_MOVSX_RM8) &&
                (o.r2 & 15u) == RBP && (int32_t)(int64_t)o.imm < 0;
            bool is_pure_def = (op == IR_MOV_RR64 || op == IR_MOV_RR32 ||
                                op == IR_MOV_RI64 || op == IR_MOV_RI32 ||
                                op == IR_LEA || op == IR_MOVZX_RR8 || op == IR_MOVSX_RR8 ||
                                op == IR_MOVZX_RR16 || op == IR_MOVSX_RR16 || op == IR_MOVSXD_RR ||
                                is_pure_local_load);
            bool is_pure_alu =
                (op == IR_ADD_RI64 || op == IR_SUB_RI64 || op == IR_AND_RI64 || op == IR_OR_RI64 || op == IR_XOR_RI64 ||
                 op == IR_ADD_RI32 || op == IR_SUB_RI32 || op == IR_AND_RI32 || op == IR_OR_RI32 || op == IR_XOR_RI32 ||
                 op == IR_ADD_RR64 || op == IR_SUB_RR64 || op == IR_AND_RR64 || op == IR_OR_RR64 || op == IR_XOR_RR64 ||
                 op == IR_ADD_RR32 || op == IR_SUB_RR32 || op == IR_AND_RR32 || op == IR_OR_RR32 || op == IR_XOR_RR32 ||
                 op == IR_SHL_I64  || op == IR_SHR_I64  || op == IR_SAR_I64  ||
                 op == IR_NEG64    || op == IR_NOT64    || op == IR_NEG32    || op == IR_NOT32 ||
                 op == IR_IMUL_RR64 || op == IR_IMUL_RRI64 || op == IR_IMUL_RR32);
            if (is_pure_def || is_pure_alu) {
                uint8_t dst = o.r1 & 15u;
                bool clobbers_fl = is_pure_alu || ((op == IR_MOV_RI32 || op == IR_MOV_RI64) && o.imm == 0ULL);
                if (dst != RSP && dst != RBP && (live_gpr & (1u << dst)) == 0u && !(clobbers_fl && flags_live)) {
                    o.op = IR_NOP;
                    changed = true;
                    continue;
                }
            }
            uint16_t wg = op_written_gprs(o);
            uint16_t rg = op_read_gprs_exact(o);
            live_gpr = (uint16_t)((live_gpr & ~wg) | rg);
            if (op == IR_CMP_RR64 || op == IR_CMP_RR32 || op == IR_CMP_RI64 || op == IR_CMP_RI32 ||
                op == IR_TEST_RR64 || op == IR_TEST_RR32 || op == IR_UCOMISD || op == IR_UCOMISS)
                flags_live = false;
            else if (op == IR_ADD_RR64 || op == IR_SUB_RR64 || op == IR_AND_RR64 || op == IR_OR_RR64 || op == IR_XOR_RR64 ||
                     op == IR_ADD_RR32 || op == IR_SUB_RR32 || op == IR_AND_RR32 || op == IR_OR_RR32 || op == IR_XOR_RR32 ||
                     op == IR_ADD_RI64 || op == IR_SUB_RI64 || op == IR_AND_RI64 || op == IR_OR_RI64 || op == IR_XOR_RI64 ||
                     op == IR_ADD_RI32 || op == IR_SUB_RI32 || op == IR_AND_RI32 || op == IR_OR_RI32 || op == IR_XOR_RI32)
                flags_live = false;
        }
        return changed;
    };

    for (int c_iter = 0; c_iter < 3; c_iter++) {
        // Wave 15F: Per-slot RBP escape analysis for Pass B forwarding
        // Only stack slots whose address actually escapes via IR_LEA [RBP, d] can alias heap pointers!
        bool all_rbp_esc = false;
        int32_t esc_d[128];
        int32_t esc_sp[128];
        int n_esc = 0;
        for (uint32_t i = 3u; i < n; i++) {
            const IrOp& o = ops[i];
            if (o.op == IR_NOP) continue;
            if ((o.op == IR_MOV_RR64 && (o.r2 & 15u) == RBP) ||
                o.op == IR_INLINE_ASM || o.op == IR_RAW_BYTES) {
                all_rbp_esc = true; break;
            }
            if (o.op == IR_LEA && (o.r2 & 15u) == RBP) {
                int32_t ld = (int32_t)(int64_t)o.imm;
                int32_t lsp = o.aux ? (int32_t)o.aux : 1024;
                bool dup = false;
                for (int k = 0; k < n_esc; k++) {
                    if (esc_d[k] == ld) { if (lsp > esc_sp[k]) esc_sp[k] = lsp; dup = true; break; }
                }
                if (!dup) {
                    if (n_esc < 128) { esc_d[n_esc] = ld; esc_sp[n_esc] = lsp; n_esc++; }
                    else { all_rbp_esc = true; break; }
                }
            }
        }
        bool func_has_rbp_lea = (all_rbp_esc || n_esc > 0);
        auto is_stk_escaped = [&](int32_t d, uint8_t sz) -> bool {
            if (all_rbp_esc) return true;
            for (int k = 0; k < n_esc; k++) {
                if (d < esc_d[k] + esc_sp[k] && esc_d[k] < d + (int32_t)sz) return true;
            }
            return false;
        };

        // Pass B: Forward intra-block base+offset (LEA & MOV+ADD/SUB) folding + copy-prop + [RBP,-off] CSE
        uint8_t copy_of[16];
        uint8_t lea_base[16];
        int32_t lea_disp[16];
        uint8_t k_ok[16];
        uint64_t k_val[16];
        int32_t stk_disp[16];
        uint8_t stk_sz[16];
        uint8_t stk_reg[16];
        uint8_t stk_ext[16]; // bit0=zext-from-sz, bit1=sext-from-sz
        uint8_t stk_k_ok[16];
        uint64_t stk_k_val[16];
        int32_t stk_alias_d[16];   // Wave 29: stack-to-stack copy source [RBP, d] (< 0 if valid)
        uint8_t stk_alias_sz[16];
        int32_t reg_stk_d[16];     // Wave 29: GPR currently holding value loaded from [RBP, d] (< 0 if valid)
        uint8_t reg_stk_sz[16];
        uint8_t trunc_of[16];      // Wave 29: GPR whose low trunc_sz bytes equal trunc_of[r] (for narrow stores)
        uint8_t trunc_sz[16];
        int     nstk = 0;
        int     stk_rr = 0;
        // Wave 9C: Alias-safe intra-BB non-RBP [base, #off] load/store forwarding & CSE
        uint8_t mem_base[16];
        int32_t mem_disp[16];
        uint8_t mem_sz[16];
        uint8_t mem_reg[16];
        uint8_t mem_ext[16]; // bit0=zext-from-sz, bit1=sext-from-sz
        int     nmem = 0;
        int     mem_rr = 0;
        uint16_t zext32_mask = 0u;
        uint16_t sext32_mask = 0u; // Wave 9C: bits 63..32 == bit 31 (already sign-extended 32->64)
        uint16_t zext8_mask  = 0u; // Wave 13A: bits 63..8 == 0 (already zero-extended 8->64)
        uint16_t zext16_mask = 0u; // Wave 13A: bits 63..16 == 0 (already zero-extended 16->64)
        bool     cmp_k_valid = false;
        bool     cmp_is32    = false;
        bool     cmp_is_test = false;
        uint64_t cmp_lhs     = 0ULL;
        uint64_t cmp_rhs     = 0ULL;
        bool     v128_valid  = false;
        uint8_t  v128_xreg   = 0u;
        int32_t  v128_disp   = 0;

        auto reset_fwd = [&]() {
            for (int r = 0; r < 16; r++) {
                copy_of[r] = 0xFFu; lea_base[r] = 0xFFu; lea_disp[r] = 0;
                k_ok[r] = 0u; k_val[r] = 0ULL;
                reg_stk_d[r] = 0; reg_stk_sz[r] = 0u;
                trunc_of[r] = 0xFFu; trunc_sz[r] = 0u;
            }
            for (int s = 0; s < 16; s++) { stk_alias_d[s] = 0; stk_alias_sz[s] = 0u; }
            nstk = 0;
            stk_rr = 0;
            nmem = 0;
            mem_rr = 0;
            zext32_mask = 0u;
            sext32_mask = 0u;
            zext8_mask  = 0u;
            zext16_mask = 0u;
            cmp_k_valid = false;
            v128_valid = false;
        };
        auto kill_reg = [&](uint8_t r) {
            r &= 15u;
            copy_of[r] = 0xFFu;
            lea_base[r] = 0xFFu;
            k_ok[r] = 0u;
            reg_stk_d[r] = 0;
            reg_stk_sz[r] = 0u;
            trunc_of[r] = 0xFFu;
            trunc_sz[r] = 0u;
            zext32_mask &= (uint16_t)~(1u << r);
            sext32_mask &= (uint16_t)~(1u << r);
            zext8_mask  &= (uint16_t)~(1u << r);
            zext16_mask &= (uint16_t)~(1u << r);
            for (int j = 0; j < 16; j++) {
                if (copy_of[j] == r) copy_of[j] = 0xFFu;
                if (lea_base[j] == r) lea_base[j] = 0xFFu;
                if (trunc_of[j] == r) { trunc_of[j] = 0xFFu; trunc_sz[j] = 0u; }
            }
            for (int s = 0; s < nstk; s++) {
                if (stk_reg[s] == r) {
                    if (stk_k_ok[s] || stk_alias_d[s] < 0) stk_reg[s] = 0xFFu;
                    else                                   stk_sz[s] = 0u;
                }
            }
            for (int m = 0; m < nmem; m++) if (mem_base[m] == r || mem_reg[m] == r) mem_sz[m] = 0u;
        };
        auto inv_stk_range = [&](int32_t b0, int32_t b1) {
            for (int r = 0; r < 16; r++) {
                if (reg_stk_d[r] < 0) {
                    int32_t a0 = reg_stk_d[r], a1 = a0 + (int32_t)reg_stk_sz[r];
                    if (a0 < b1 && b0 < a1) { reg_stk_d[r] = 0; reg_stk_sz[r] = 0u; }
                }
            }
            for (int s = 0; s < nstk; s++) {
                if (stk_sz[s] == 0u) continue;
                int32_t a0 = stk_disp[s], a1 = a0 + (int32_t)stk_sz[s];
                if (a0 < b1 && b0 < a1) { stk_sz[s] = 0u; stk_alias_d[s] = 0; stk_alias_sz[s] = 0u; continue; }
                if (stk_alias_d[s] < 0) {
                    int32_t c0 = stk_alias_d[s], c1 = c0 + (int32_t)stk_alias_sz[s];
                    if (c0 < b1 && b0 < c1) {
                        stk_alias_d[s] = 0; stk_alias_sz[s] = 0u;
                        if (stk_reg[s] == 0xFFu && !stk_k_ok[s]) stk_sz[s] = 0u;
                    }
                }
            }
        };
        auto inv_stk_escaped = [&]() {
            if (all_rbp_esc) {
                nstk = 0;
                for (int r = 0; r < 16; r++) { reg_stk_d[r] = 0; reg_stk_sz[r] = 0u; }
            } else if (n_esc > 0) {
                for (int r = 0; r < 16; r++) {
                    if (reg_stk_d[r] < 0 && is_stk_escaped(reg_stk_d[r], reg_stk_sz[r])) {
                        reg_stk_d[r] = 0; reg_stk_sz[r] = 0u;
                    }
                }
                for (int s = 0; s < nstk; s++) {
                    if (stk_sz[s] == 0u) continue;
                    if (is_stk_escaped(stk_disp[s], stk_sz[s])) {
                        stk_sz[s] = 0u; stk_alias_d[s] = 0; stk_alias_sz[s] = 0u;
                        continue;
                    }
                    if (stk_alias_d[s] < 0 && is_stk_escaped(stk_alias_d[s], stk_alias_sz[s])) {
                        stk_alias_d[s] = 0; stk_alias_sz[s] = 0u;
                        if (stk_reg[s] == 0xFFu && !stk_k_ok[s]) stk_sz[s] = 0u;
                    }
                }
            }
        };
        auto record_stk = [&](int32_t d, uint8_t sz, uint8_t reg, uint8_t ext) {
            if (reg == RSP || reg == RBP) return;
            uint8_t sk = (reg < 16u && k_ok[reg]) ? 1u : 0u;
            uint64_t sv = sk ? k_val[reg] : 0ULL;
            int32_t ad = 0; uint8_t asz = 0u;
            if (reg < 16u && reg_stk_d[reg] < 0 && reg_stk_sz[reg] >= sz) {
                int32_t s0 = reg_stk_d[reg], s1 = s0 + (int32_t)sz;
                if (!(s0 < d + (int32_t)sz && d < s1)) { ad = s0; asz = sz; }
            }
            int free_s = -1;
            for (int s = 0; s < nstk; s++) {
                if (stk_sz[s] == 0u) { if (free_s < 0) free_s = s; continue; }
                if (stk_disp[s] == d && stk_sz[s] == sz && stk_reg[s] == reg) {
                    stk_ext[s] = ext; stk_k_ok[s] = sk; stk_k_val[s] = sv;
                    if (ad < 0) { stk_alias_d[s] = ad; stk_alias_sz[s] = asz; }
                    return;
                }
            }
            if (free_s < 0) {
                if (nstk < 16) free_s = nstk++;
                else { free_s = stk_rr; stk_rr = (stk_rr + 1) & 15; }
            }
            stk_disp[free_s]     = d;
            stk_sz[free_s]       = sz;
            stk_reg[free_s]      = reg;
            stk_ext[free_s]      = ext;
            stk_k_ok[free_s]     = sk;
            stk_k_val[free_s]    = sv;
            stk_alias_d[free_s]  = ad;
            stk_alias_sz[free_s] = asz;
        };
        auto record_mem = [&](uint8_t base, int32_t d, uint8_t sz, uint8_t reg, uint8_t ext) {
            if (base == RSP || base == RBP || reg == RSP || reg == RBP || base == reg) return;
            int free_m = -1;
            for (int m = 0; m < nmem; m++) {
                if (mem_sz[m] == 0u) { if (free_m < 0) free_m = m; continue; }
                if (mem_base[m] == base && mem_disp[m] == d && mem_sz[m] == sz && mem_reg[m] == reg) {
                    mem_ext[m] = ext; return;
                }
            }
            if (free_m < 0) {
                if (nmem < 16) free_m = nmem++;
                else { free_m = mem_rr; mem_rr = (mem_rr + 1) & 15; }
            }
            mem_base[free_m] = base;
            mem_disp[free_m] = d;
            mem_sz[free_m]   = sz;
            mem_reg[free_m]  = reg;
            mem_ext[free_m]  = ext;
        };
        reset_fwd();

        for (uint32_t i = 3u; i < n; i++) {
            if (is_tgt(i)) reset_fwd();
            IrOp& o = ops[i];
            uint8_t op = o.op;
            if (op == IR_NOP) continue;

            // Constant-branch & constant-SETCC folding when preceding CMP/TEST had known constants
            if ((op == IR_JCC || op == IR_SETCC) && cmp_k_valid) {
                uint8_t cc = o.r1;
                int8_t taken = -1;
                if (cmp_is_test) {
                    if (cc == CC_E)  taken = (cmp_lhs == 0ULL) ? 1 : 0;
                    else if (cc == CC_NE) taken = (cmp_lhs != 0ULL) ? 1 : 0;
                } else if (cmp_is32) {
                    uint32_t a = (uint32_t)cmp_lhs, b = (uint32_t)cmp_rhs;
                    int32_t sa = (int32_t)a, sb = (int32_t)b;
                    switch (cc) {
                        case CC_E:  taken = (a == b); break;
                        case CC_NE: taken = (a != b); break;
                        case CC_B:  taken = (a <  b); break;
                        case CC_AE: taken = (a >= b); break;
                        case CC_BE: taken = (a <= b); break;
                        case CC_A:  taken = (a >  b); break;
                        case CC_L:  taken = (sa <  sb); break;
                        case CC_GE: taken = (sa >= sb); break;
                        case CC_LE: taken = (sa <= sb); break;
                        case CC_G:  taken = (sa >  sb); break;
                        default: break;
                    }
                } else {
                    uint64_t a = cmp_lhs, b = cmp_rhs;
                    int64_t sa = (int64_t)a, sb = (int64_t)b;
                    switch (cc) {
                        case CC_E:  taken = (a == b); break;
                        case CC_NE: taken = (a != b); break;
                        case CC_B:  taken = (a <  b); break;
                        case CC_AE: taken = (a >= b); break;
                        case CC_BE: taken = (a <= b); break;
                        case CC_A:  taken = (a >  b); break;
                        case CC_L:  taken = (sa <  sb); break;
                        case CC_GE: taken = (sa >= sb); break;
                        case CC_LE: taken = (sa <= sb); break;
                        case CC_G:  taken = (sa >  sb); break;
                        default: break;
                    }
                }
                if (op == IR_JCC) {
                    if (taken == 0) {
                        o.op = IR_NOP;
                        continue;
                    } else if (taken == 1) {
                        o.op = IR_JMP;
                        o.r1 = 0; o.r2 = 0;
                        reset_fwd();
                        continue;
                    }
                } else if (taken >= 0) {
                    uint8_t dst = o.r2 & 15u;
                    if (dst != RSP && dst != RBP) {
                        o.op = IR_MOV_RI32;
                        o.r1 = dst;
                        o.r2 = 0;
                        o.imm = (uint64_t)(uint32_t)taken;
                        kill_reg(dst);
                        k_ok[dst] = 1u;
                        k_val[dst] = (uint64_t)(uint32_t)taken;
                        zext32_mask |= (uint16_t)(1u << dst);
                        sext32_mask |= (uint16_t)(1u << dst);
                        if (taken == 0) cmp_k_valid = false;
                        continue;
                    }
                }
            }

            if (op == IR_JCC && (o.flags & 0x30u) == 0u) { cmp_k_valid = false; continue; }
            if (is_barrier_or_cf(op) || (o.flags & 0x30u) != 0u) { reset_fwd(); continue; }

            uint8_t r1 = o.r1 & 15u, r2 = o.r2 & 15u;
            int32_t disp = (int32_t)(int64_t)o.imm;

            // Track constant loads & comparisons
            if (op == IR_MOV_RI64 || op == IR_MOV_RI32) {
                kill_reg(r1);
                uint64_t kv = (op == IR_MOV_RI32) ? (uint64_t)(uint32_t)o.imm : o.imm;
                if (r1 != RSP && r1 != RBP) {
                    k_ok[r1] = 1u;
                    k_val[r1] = kv;
                }
                if (op == IR_MOV_RI32 || (kv >> 32) == 0ULL) zext32_mask |= (uint16_t)(1u << r1);
                if ((uint64_t)(int64_t)(int32_t)kv == kv) sext32_mask |= (uint16_t)(1u << r1);
                if (o.imm == 0ULL) cmp_k_valid = false; // lowered to xor on x86-64
                continue;
            }
            if ((op == IR_XOR_RR32 || op == IR_XOR_RR64) && r1 == r2) {
                kill_reg(r1);
                if (r1 != RSP && r1 != RBP) { k_ok[r1] = 1u; k_val[r1] = 0ULL; }
                zext32_mask |= (uint16_t)(1u << r1);
                sext32_mask |= (uint16_t)(1u << r1);
                cmp_k_valid = false;
                continue;
            }
            if (op == IR_CMP_RI64 || op == IR_CMP_RI32) {
                if (copy_of[r1] != 0xFFu) { o.r1 = copy_of[r1]; r1 = o.r1; }
                if (k_ok[r1]) {
                    cmp_k_valid = true;
                    cmp_is_test = false;
                    cmp_is32    = (op == IR_CMP_RI32);
                    cmp_lhs     = cmp_is32 ? (uint64_t)(uint32_t)k_val[r1] : k_val[r1];
                    cmp_rhs     = cmp_is32 ? (uint64_t)(uint32_t)o.imm : (uint64_t)(int64_t)(int32_t)o.imm;
                } else {
                    cmp_k_valid = false;
                }
                continue;
            }
            if (op == IR_CMP_RR64 || op == IR_CMP_RR32) {
                if (copy_of[r1] != 0xFFu) { o.r1 = copy_of[r1]; r1 = o.r1; }
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                if (k_ok[r1] && k_ok[r2]) {
                    cmp_k_valid = true;
                    cmp_is_test = false;
                    cmp_is32    = (op == IR_CMP_RR32);
                    cmp_lhs     = cmp_is32 ? (uint64_t)(uint32_t)k_val[r1] : k_val[r1];
                    cmp_rhs     = cmp_is32 ? (uint64_t)(uint32_t)k_val[r2] : k_val[r2];
                } else {
                    if (k_ok[r2]) {
                        int64_t kv = (op == IR_CMP_RR32) ? (int64_t)(int32_t)(uint32_t)k_val[r2] : (int64_t)k_val[r2];
                        if (kv >= -4095LL && kv <= 4095LL) {
                            o.op = (op == IR_CMP_RR32) ? IR_CMP_RI32 : IR_CMP_RI64;
                            o.r2 = 0u;
                            o.imm = (uint64_t)(int64_t)(int32_t)kv;
                        }
                    }
                    cmp_k_valid = false;
                }
                continue;
            }
            if (op == IR_TEST_RR64 || op == IR_TEST_RR32) {
                if (copy_of[r1] != 0xFFu) { o.r1 = copy_of[r1]; r1 = o.r1; }
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                if (k_ok[r1] && k_ok[r2]) {
                    cmp_k_valid = true;
                    cmp_is_test = true;
                    cmp_is32    = (op == IR_TEST_RR32);
                    cmp_lhs     = cmp_is32 ? (uint64_t)((uint32_t)k_val[r1] & (uint32_t)k_val[r2])
                                           : (k_val[r1] & k_val[r2]);
                    cmp_rhs     = 0ULL;
                } else {
                    cmp_k_valid = false;
                }
                continue;
            }

            // Fold indirect load/store via tracked base+offset (LEA or MOV+ADD_RI64/SUB_RI64)
            if (is_rbp_mem_store(op)) v128_valid = false;
            if (is_rbp_mem_store(op) && r1 != RBP && lea_base[r1] != 0xFFu) {
                int64_t sum = (int64_t)lea_disp[r1] + (int64_t)disp;
                if (sum >= -0x7FFF0000LL && sum <= 0x7FFF0000LL) {
                    uint8_t nb = lea_base[r1];
                    o.r1 = nb;
                    o.imm = (uint64_t)(int64_t)(int32_t)sum;
                    r1 = nb;
                    disp = (int32_t)sum;
                }
            } else if (is_rbp_mem_load_or_lea(op) && op != IR_LEA && r2 != RBP && lea_base[r2] != 0xFFu) {
                int64_t sum = (int64_t)lea_disp[r2] + (int64_t)disp;
                if (sum >= -0x7FFF0000LL && sum <= 0x7FFF0000LL) {
                    uint8_t nb = lea_base[r2];
                    o.r2 = nb;
                    o.imm = (uint64_t)(int64_t)(int32_t)sum;
                    r2 = nb;
                    disp = (int32_t)sum;
                }
            }

            // Redundant 32-bit self-move elimination + copy tracking when src is already zext32
            if (op == IR_MOV_RR32) {
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                bool src_z32 = ((zext32_mask & (1u << r2)) != 0u);
                bool src_s32 = ((sext32_mask & (1u << r2)) != 0u);
                if (r1 == r2 && src_z32) { o.op = IR_NOP; continue; }
                bool src_k = (k_ok[r2] != 0u);
                uint64_t src_kv = (uint64_t)(uint32_t)k_val[r2];
                int32_t src_sd = reg_stk_d[r2];
                uint8_t src_ssz = reg_stk_sz[r2];
                kill_reg(r1);
                if (src_z32 && r1 != RSP && r1 != RBP && r2 != RSP && r2 != RBP) copy_of[r1] = r2;
                if (r1 != r2 && r1 != RSP && r1 != RBP && r2 != RSP && r2 != RBP) { trunc_of[r1] = r2; trunc_sz[r1] = 4u; }
                if (r1 != RSP && r1 != RBP && src_sd < 0 && src_ssz >= 4u) { reg_stk_d[r1] = src_sd; reg_stk_sz[r1] = 4u; }
                zext32_mask |= (uint16_t)(1u << r1);
                if ((src_z32 && src_s32) || (src_k && (src_kv & 0x80000000ULL) == 0ULL))
                    sext32_mask |= (uint16_t)(1u << r1);
                if (src_k && r1 != RSP && r1 != RBP) { k_ok[r1] = 1u; k_val[r1] = src_kv; }
                continue;
            }

            // Copy-propagate source registers on loads/stores/moves
            if (op == IR_MOV_RR64) {
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                if (r1 == r2) { o.op = IR_NOP; continue; }
                uint8_t src_lb = lea_base[r2];
                int32_t src_ld = lea_disp[r2];
                int32_t src_sd = reg_stk_d[r2];
                uint8_t src_ssz = reg_stk_sz[r2];
                bool src_z32 = ((zext32_mask & (1u << r2)) != 0u);
                bool src_s32 = ((sext32_mask & (1u << r2)) != 0u);
                bool src_z8  = ((zext8_mask  & (1u << r2)) != 0u);
                bool src_z16 = ((zext16_mask & (1u << r2)) != 0u);
                bool src_k = (k_ok[r2] != 0u);
                uint64_t src_kv = k_val[r2];
                // Wave 12B: Materialize small non-zero constants directly into r1 to break
                // false register dependencies (e.g. MOV rcx, 1; ...; MOV rax, rcx -> MOV rax, 1).
                if (src_k && r1 != RSP && r1 != RBP && src_kv != 0ULL &&
                    (src_kv <= 0xFFFFULL || src_kv >= 0xFFFFFFFFFFFF0000ULL)) {
                    o.op = IR_MOV_RI64;
                    o.r2 = 0;
                    o.imm = src_kv;
                    kill_reg(r1);
                    k_ok[r1] = 1u;
                    k_val[r1] = src_kv;
                    if (src_kv <= 0xFFFFULL) {
                        zext32_mask |= (uint16_t)(1u << r1);
                        sext32_mask |= (uint16_t)(1u << r1);
                        zext16_mask |= (uint16_t)(1u << r1);
                        if (src_kv <= 0xFFULL) zext8_mask |= (uint16_t)(1u << r1);
                    } else {
                        sext32_mask |= (uint16_t)(1u << r1);
                    }
                    continue;
                }
                kill_reg(r1);
                if (r1 != RSP && r1 != RBP && r2 != RSP && r2 != RBP) copy_of[r1] = r2;
                if (r1 != RSP && r1 != RBP && src_sd < 0) { reg_stk_d[r1] = src_sd; reg_stk_sz[r1] = src_ssz; }
                if (src_lb != 0xFFu && src_lb != r1 && r1 != RSP && r1 != RBP) {
                    lea_base[r1] = src_lb; lea_disp[r1] = src_ld;
                }
                if (src_z32) zext32_mask |= (uint16_t)(1u << r1);
                if (src_s32) sext32_mask |= (uint16_t)(1u << r1);
                if (src_z8)  zext8_mask  |= (uint16_t)(1u << r1);
                if (src_z16) zext16_mask |= (uint16_t)(1u << r1);
                if (src_k && r1 != RSP && r1 != RBP) { k_ok[r1] = 1u; k_val[r1] = src_kv; }
                continue;
            }
            if (op == IR_LEA) {
                uint8_t nb = 0xFFu;
                int64_t sum = (int64_t)disp;
                if (r2 != RSP && r1 != RSP && r1 != RBP) {
                    if (lea_base[r2] != 0xFFu) {
                        nb = lea_base[r2];
                        sum = (int64_t)lea_disp[r2] + (int64_t)disp;
                    } else if (copy_of[r2] != 0xFFu) {
                        nb = copy_of[r2];
                    } else {
                        nb = r2;
                    }
                }
                kill_reg(r1);
                if (nb != 0xFFu && nb != r1 && sum >= -0x7FFF0000LL && sum <= 0x7FFF0000LL) {
                    lea_base[r1] = nb;
                    lea_disp[r1] = (int32_t)sum;
                }
                continue;
            }
            auto next_reads_flags = [&](uint32_t idx) -> bool {
                uint32_t j = idx + 1u;
                while (j < n && ops[j].op == IR_NOP) j++;
                if (j >= n) return false;
                uint8_t nop = ops[j].op;
                return (nop == IR_JCC || nop == IR_SETCC || is_barrier_or_cf(nop));
            };
            if ((op == IR_NEG32 || op == IR_NEG64 || op == IR_NOT32 || op == IR_NOT64) &&
                r1 != RSP && r1 != RBP && k_ok[r1] && !next_reads_flags(i)) {
                uint64_t nv = 0ULL;
                if (op == IR_NEG32)      nv = (uint64_t)(uint32_t)(-(int32_t)(uint32_t)k_val[r1]);
                else if (op == IR_NEG64) nv = (uint64_t)(-(int64_t)k_val[r1]);
                else if (op == IR_NOT32) nv = (uint64_t)(uint32_t)(~(uint32_t)k_val[r1]);
                else                     nv = ~k_val[r1];
                o.op = ((nv >> 32) == 0ULL) ? IR_MOV_RI32 : IR_MOV_RI64;
                o.r2 = 0;
                o.imm = nv;
                kill_reg(r1);
                k_ok[r1] = 1u;
                k_val[r1] = nv;
                if ((nv >> 32) == 0ULL) zext32_mask |= (uint16_t)(1u << r1);
                cmp_k_valid = false;
                continue;
            }
            if ((op == IR_MOVSXD_RR || op == IR_MOVZX_RR8 || op == IR_MOVSX_RR8 ||
                 op == IR_MOVZX_RR16 || op == IR_MOVSX_RR16) &&
                r1 != RSP && r1 != RBP && k_ok[r2]) {
                uint64_t sv = k_val[r2];
                uint64_t nv = 0ULL;
                if (op == IR_MOVSXD_RR)       nv = (uint64_t)(int64_t)(int32_t)(uint32_t)sv;
                else if (op == IR_MOVZX_RR8)  nv = (uint64_t)(uint8_t)sv;
                else if (op == IR_MOVSX_RR8)  nv = (uint64_t)(int64_t)(int8_t)(uint8_t)sv;
                else if (op == IR_MOVZX_RR16) nv = (uint64_t)(uint16_t)sv;
                else                          nv = (uint64_t)(int64_t)(int16_t)(uint16_t)sv;
                o.op = ((nv >> 32) == 0ULL) ? IR_MOV_RI32 : IR_MOV_RI64;
                o.r2 = 0;
                o.imm = nv;
                kill_reg(r1);
                k_ok[r1] = 1u;
                k_val[r1] = nv;
                if ((nv >> 32) == 0ULL) zext32_mask |= (uint16_t)(1u << r1);
                if ((uint64_t)(int64_t)(int32_t)nv == nv) sext32_mask |= (uint16_t)(1u << r1);
                if (nv == 0ULL) cmp_k_valid = false;
                continue;
            }
            // Wave 13A: Redundant IR_MOVZX_RR8 / IR_MOVZX_RR16 elimination when src is already zero-extended!
            if (op == IR_MOVZX_RR8 || op == IR_MOVZX_RR16) {
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                bool already_z = (op == IR_MOVZX_RR8)
                    ? ((zext8_mask & (1u << r2)) != 0u)
                    : ((zext16_mask & (1u << r2)) != 0u);
                if (already_z) {
                    if (r1 == r2) { o.op = IR_NOP; continue; }
                    o.op = IR_MOV_RR64;
                    bool src_z8  = ((zext8_mask  & (1u << r2)) != 0u);
                    bool src_z16 = ((zext16_mask & (1u << r2)) != 0u);
                    bool src_k = (k_ok[r2] != 0u);
                    uint64_t src_kv = k_val[r2];
                    kill_reg(r1);
                    if (r1 != RSP && r1 != RBP && r2 != RSP && r2 != RBP) copy_of[r1] = r2;
                    zext32_mask |= (uint16_t)(1u << r1);
                    sext32_mask |= (uint16_t)(1u << r1);
                    if (src_z8)  zext8_mask  |= (uint16_t)(1u << r1);
                    if (src_z16) zext16_mask |= (uint16_t)(1u << r1);
                    if (src_k && r1 != RSP && r1 != RBP) { k_ok[r1] = 1u; k_val[r1] = src_kv; }
                    continue;
                }
            }
            // Wave 13A: Unsigned IR_DIV64 / IR_DIV32 power-of-2 strength reduction!
            // Converts `xor rdx, rdx; mov r, 2^k; div r` into single-cycle shift (quotient) or mask (remainder).
            if ((op == IR_DIV64 || op == IR_DIV32) && k_ok[r1] && k_ok[RDX] && k_val[RDX] == 0ULL) {
                uint64_t dv = (op == IR_DIV32) ? (uint64_t)(uint32_t)k_val[r1] : k_val[r1];
                // Wave 40: Fold constant unsigned division (e.g. sizeof(U64)/sizeof(U32) = 8/4 -> 2)!
                if (dv != 0ULL && k_ok[RAX]) {
                    uint64_t nv = (op == IR_DIV32) ? (uint64_t)(uint32_t)k_val[RAX] : k_val[RAX];
                    uint64_t qv = nv / dv;
                    uint64_t rv = nv % dv;
                    if (rv == 0ULL) {
                        o.op = ((qv >> 32) == 0ULL) ? IR_MOV_RI32 : IR_MOV_RI64;
                        o.r1 = RAX; o.r2 = 0; o.imm = qv;
                        kill_reg(RAX);
                        k_ok[RAX] = 1u; k_val[RAX] = qv;
                        if ((qv >> 32) == 0ULL) zext32_mask |= (uint16_t)(1u << RAX);
                        if ((uint64_t)(int64_t)(int32_t)qv == qv) sext32_mask |= (uint16_t)(1u << RAX);
                        cmp_k_valid = false;
                        continue;
                    }
                }
                if (dv >= 2ULL && (dv & (dv - 1ULL)) == 0ULL) {
                    uint8_t sh = (uint8_t)(__ffsll((long long)dv) - 1);
                    // Check whether RDX (remainder) or RAX (quotient) is dead after i in this basic block
                    bool rdx_dead = false, rax_dead = false;
                    bool rdx_read = false, rax_read = false;
                    auto check_dead_branch = [&](uint32_t start_idx, uint8_t reg) -> bool {
                        uint32_t p = start_idx;
                        int hops = 0;
                        for (int st = 0; st < 16 && p < n; st++, p++) {
                            uint8_t pop = ops[p].op;
                            if (pop == IR_NOP) continue;
                            if (pop == IR_JMP && hops < 1 && ops[p].imm < n) {
                                p = (uint32_t)ops[p].imm - 1u;
                                hops++;
                                continue;
                            }
                            if (pop == IR_RET || pop == IR_LEAVE) return (reg != RAX);
                            if (is_barrier_or_cf(pop) || pop == IR_CALL_SYM || pop == IR_CALL_R64 || pop == IR_JCC)
                                return false;
                            if (op_read_gprs_exact(ops[p]) & (1u << reg)) return false;
                            if (op_written_gprs(ops[p]) & (1u << reg)) return true;
                        }
                        return false;
                    };
                    uint32_t j = i + 1u;
                    int jmp_hops = 0;
                    for (int steps = 0; steps < 24 && j < n; steps++, j++) {
                        uint8_t jop = ops[j].op;
                        if (jop == IR_NOP) continue;
                        if (jop == IR_JMP && jmp_hops < 2 && ops[j].imm < n) {
                            j = (uint32_t)ops[j].imm - 1u;
                            jmp_hops++;
                            continue;
                        }
                        if (jop == IR_JCC && ops[j].imm < n) {
                            if (!rdx_dead && !rdx_read &&
                                check_dead_branch(j + 1u, RDX) && check_dead_branch((uint32_t)ops[j].imm, RDX))
                                rdx_dead = true;
                            if (!rax_dead && !rax_read &&
                                check_dead_branch(j + 1u, RAX) && check_dead_branch((uint32_t)ops[j].imm, RAX))
                                rax_dead = true;
                            break;
                        }
                        if (is_barrier_or_cf(jop) || jop == IR_CALL_SYM || jop == IR_CALL_R64) break;
                        uint16_t rg = op_read_gprs_exact(ops[j]);
                        uint16_t wg = op_written_gprs(ops[j]);
                        if (!rdx_dead && !rdx_read) {
                            if (rg & (1u << RDX)) rdx_read = true;
                            else if (wg & (1u << RDX)) rdx_dead = true;
                        }
                        if (!rax_dead && !rax_read) {
                            if (rg & (1u << RAX)) rax_read = true;
                            else if (wg & (1u << RAX)) rax_dead = true;
                        }
                        if ((rdx_dead || rdx_read) && (rax_dead || rax_read)) break;
                    }
                    // Also check immediate preceding op for `xor rdx, rdx` / `mov rdx, 0` (gives us a free slot if needed)
                    int32_t prev_z = -1;
                    if (!is_tgt(i) && i > 3u) {
                        uint32_t p = i - 1u;
                        while (p > 3u && ops[p].op == IR_NOP && !is_tgt(p)) p--;
                        uint8_t pop = ops[p].op;
                        if (((pop == IR_XOR_RR32 || pop == IR_XOR_RR64) && (ops[p].r1 & 15u) == RDX && (ops[p].r2 & 15u) == RDX) ||
                            ((pop == IR_MOV_RI32 || pop == IR_MOV_RI64) && (ops[p].r1 & 15u) == RDX && ops[p].imm == 0ULL)) {
                            prev_z = (int32_t)p;
                        }
                    }
                    if (rdx_dead && !rdx_read) {
                        bool ok_shr = (op == IR_DIV64) || ((zext32_mask & (1u << RAX)) != 0u);
                        if (!ok_shr && op == IR_DIV32 && prev_z >= 0) {
                            // Zero-extend EAX -> RAX in prev_z slot, then 64-bit logical shift right!
                            ops[prev_z].op = IR_MOV_RR32;
                            ops[prev_z].r1 = RAX;
                            ops[prev_z].r2 = RAX;
                            ops[prev_z].imm = 0ULL;
                            ok_shr = true;
                        }
                        if (ok_shr) {
                            o.op = IR_SHR_I64;
                            o.r1 = RAX;
                            o.r2 = sh;
                            o.imm = 0ULL;
                            kill_reg(RAX);
                            if (op == IR_DIV32 || sh >= 32u) zext32_mask |= (uint16_t)(1u << RAX);
                            if (sh >= 33u || (op == IR_DIV32 && sh >= 1u)) sext32_mask |= (uint16_t)(1u << RAX);
                            cmp_k_valid = false;
                            continue;
                        }
                    } else if (rax_dead && !rax_read && prev_z >= 0 && (dv - 1ULL) <= 0x7FFFFFFFULL) {
                        ops[prev_z].op = (op == IR_DIV32) ? IR_MOV_RR32 : IR_MOV_RR64;
                        ops[prev_z].r1 = RDX;
                        ops[prev_z].r2 = RAX;
                        ops[prev_z].imm = 0ULL;
                        o.op = (op == IR_DIV32) ? IR_AND_RI32 : IR_AND_RI64;
                        o.r1 = RDX;
                        o.r2 = 0u;
                        o.imm = dv - 1ULL;
                        kill_reg(RDX);
                        if (dv <= 0x100ULL) zext8_mask |= (uint16_t)(1u << RDX);
                        if (dv <= 0x10000ULL) zext16_mask |= (uint16_t)(1u << RDX);
                        zext32_mask |= (uint16_t)(1u << RDX);
                        sext32_mask |= (uint16_t)(1u << RDX);
                        cmp_k_valid = false;
                        continue;
                    }
                }
            }
            // Wave 9C: Redundant IR_MOVSXD_RR elimination when src is already sign-extended 32->64!
            if (op == IR_MOVSXD_RR) {
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                if ((sext32_mask & (1u << r2)) != 0u) {
                    if (r1 == r2) { o.op = IR_NOP; continue; }
                    o.op = IR_MOV_RR64;
                    uint8_t src_lb = lea_base[r2];
                    int32_t src_ld = lea_disp[r2];
                    bool src_z32 = ((zext32_mask & (1u << r2)) != 0u);
                    bool src_k = (k_ok[r2] != 0u);
                    uint64_t src_kv = k_val[r2];
                    kill_reg(r1);
                    if (r1 != RSP && r1 != RBP && r2 != RSP && r2 != RBP) copy_of[r1] = r2;
                    if (src_lb != 0xFFu && src_lb != r1 && r1 != RSP && r1 != RBP) {
                        lea_base[r1] = src_lb; lea_disp[r1] = src_ld;
                    }
                    if (src_z32) zext32_mask |= (uint16_t)(1u << r1);
                    sext32_mask |= (uint16_t)(1u << r1);
                    if (src_k && r1 != RSP && r1 != RBP) { k_ok[r1] = 1u; k_val[r1] = src_kv; }
                    continue;
                }
            }
            // Wave 9C: Const-fold AND/OR/XOR/IMUL immediates when operand is known constant
            if ((op == IR_AND_RI32 || op == IR_OR_RI32 || op == IR_XOR_RI32) &&
                r1 != RSP && r1 != RBP && k_ok[r1] && !next_reads_flags(i)) {
                uint32_t a = (uint32_t)k_val[r1], b = (uint32_t)o.imm;
                uint64_t nv = (op == IR_AND_RI32) ? (uint64_t)(a & b)
                            : (op == IR_OR_RI32)  ? (uint64_t)(a | b)
                                                  : (uint64_t)(a ^ b);
                o.op = IR_MOV_RI32;
                o.r2 = 0;
                o.imm = nv;
                kill_reg(r1);
                k_ok[r1] = 1u;
                k_val[r1] = nv;
                zext32_mask |= (uint16_t)(1u << r1);
                if ((nv & 0x80000000ULL) == 0ULL) sext32_mask |= (uint16_t)(1u << r1);
                cmp_k_valid = false;
                continue;
            }
            if ((op == IR_AND_RI64 || op == IR_OR_RI64 || op == IR_XOR_RI64) &&
                r1 != RSP && r1 != RBP && k_ok[r1] && !next_reads_flags(i)) {
                uint64_t a = k_val[r1], b = (uint64_t)(int64_t)(int32_t)o.imm;
                if ((int64_t)o.imm == (int64_t)(int32_t)o.imm) {
                    uint64_t nv = (op == IR_AND_RI64) ? (a & b)
                                : (op == IR_OR_RI64)  ? (a | b)
                                                      : (a ^ b);
                    o.op = ((nv >> 32) == 0ULL) ? IR_MOV_RI32 : IR_MOV_RI64;
                    o.r2 = 0;
                    o.imm = nv;
                    kill_reg(r1);
                    k_ok[r1] = 1u;
                    k_val[r1] = nv;
                    if ((nv >> 32) == 0ULL) zext32_mask |= (uint16_t)(1u << r1);
                    if ((uint64_t)(int64_t)(int32_t)nv == nv) sext32_mask |= (uint16_t)(1u << r1);
                    cmp_k_valid = false;
                    continue;
                }
            }
            if (op == IR_IMUL_RRI64 && r1 != RSP && r1 != RBP && !next_reads_flags(i)) {
                int64_t sc = (int64_t)(int32_t)o.imm;
                if (k_ok[r2]) {
                    uint64_t nv = (uint64_t)((int64_t)k_val[r2] * sc);
                    o.op = ((nv >> 32) == 0ULL) ? IR_MOV_RI32 : IR_MOV_RI64;
                    o.r2 = 0; o.imm = nv;
                    kill_reg(r1);
                    k_ok[r1] = 1u; k_val[r1] = nv;
                    if ((nv >> 32) == 0ULL) zext32_mask |= (uint16_t)(1u << r1);
                    if ((uint64_t)(int64_t)(int32_t)nv == nv) sext32_mask |= (uint16_t)(1u << r1);
                    cmp_k_valid = false;
                    continue;
                } else if (sc == 0LL) {
                    o.op = IR_MOV_RI32; o.r2 = 0; o.imm = 0ULL;
                    kill_reg(r1);
                    k_ok[r1] = 1u; k_val[r1] = 0ULL;
                    zext32_mask |= (uint16_t)(1u << r1);
                    sext32_mask |= (uint16_t)(1u << r1);
                    cmp_k_valid = false;
                    continue;
                } else if (sc == 1LL) {
                    if (r1 == r2) { o.op = IR_NOP; continue; }
                    o.op = IR_MOV_RR64; o.imm = 0ULL;
                    bool sz32 = ((zext32_mask & (1u << r2)) != 0u);
                    bool ss32 = ((sext32_mask & (1u << r2)) != 0u);
                    kill_reg(r1);
                    if (r2 != RSP && r2 != RBP) copy_of[r1] = r2;
                    if (sz32) zext32_mask |= (uint16_t)(1u << r1);
                    if (ss32) sext32_mask |= (uint16_t)(1u << r1);
                    cmp_k_valid = false;
                    continue;
                } else if (sc == -1LL && r1 == r2) {
                    o.op = IR_NEG64; o.r2 = 0; o.imm = 0ULL;
                    kill_reg(r1);
                    cmp_k_valid = false;
                    continue;
                }
            }
            if (op == IR_IMUL_RR64 && r1 != RSP && r1 != RBP && !next_reads_flags(i)) {
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                if (k_ok[r2] && k_val[r2] == 0xFFFFFFFFFFFFFFFFULL) {
                    o.op = IR_NEG64; o.r2 = 0; o.imm = 0ULL;
                    kill_reg(r1);
                    cmp_k_valid = false;
                    continue;
                } else if (k_ok[r2] && k_val[r2] == 1ULL) {
                    o.op = IR_NOP;
                    continue;
                } else if (k_ok[r2] && k_val[r2] == 0ULL) {
                    o.op = IR_MOV_RI32; o.r2 = 0; o.imm = 0ULL;
                    kill_reg(r1);
                    k_ok[r1] = 1u; k_val[r1] = 0ULL;
                    zext32_mask |= (uint16_t)(1u << r1);
                    sext32_mask |= (uint16_t)(1u << r1);
                    cmp_k_valid = false;
                    continue;
                } else if (k_ok[r2] && k_val[r2] > 1ULL && (k_val[r2] & (k_val[r2] - 1ULL)) == 0ULL) {
                    uint8_t sh = (uint8_t)(__ffsll((long long)k_val[r2]) - 1);
                    o.op = IR_SHL_I64; o.r2 = sh; o.imm = 0ULL;
                    kill_reg(r1);
                    cmp_k_valid = false;
                    continue;
                }
            }
            if (op == IR_IMUL_RR32 && r1 != RSP && r1 != RBP && !next_reads_flags(i)) {
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                if (k_ok[r2]) {
                    uint32_t v32 = (uint32_t)k_val[r2];
                    if (v32 == 0u) {
                        o.op = IR_MOV_RI32; o.r2 = 0; o.imm = 0ULL;
                        kill_reg(r1);
                        k_ok[r1] = 1u; k_val[r1] = 0ULL;
                        zext32_mask |= (uint16_t)(1u << r1);
                        sext32_mask |= (uint16_t)(1u << r1);
                        cmp_k_valid = false;
                        continue;
                    } else if (v32 == 1u) {
                        if ((zext32_mask & (1u << r1)) != 0u) { o.op = IR_NOP; continue; }
                        o.op = IR_MOV_RR32; o.r2 = r1; o.imm = 0ULL;
                        kill_reg(r1);
                        zext32_mask |= (uint16_t)(1u << r1);
                        cmp_k_valid = false;
                        continue;
                    } else if (v32 == 0xFFFFFFFFu) {
                        o.op = IR_NEG32; o.r2 = 0; o.imm = 0ULL;
                        kill_reg(r1);
                        zext32_mask |= (uint16_t)(1u << r1);
                        cmp_k_valid = false;
                        continue;
                    } else if (v32 > 1u && (v32 & (v32 - 1u)) == 0u) {
                        // Safe to strength-reduce 32-bit mul by 2^sh -> SHL_I64 r1, sh when the
                        // immediate consumer only reads low 32 bits of r1 and r1 is overwritten next.
                        uint32_t j1 = i + 1u;
                        while (j1 < n && ops[j1].op == IR_NOP) j1++;
                        bool ok32 = false;
                        if (j1 < n && (ops[j1].flags & 0x31u) == 0u) {
                            const IrOp& n1 = ops[j1];
                            uint8_t nr1 = n1.r1 & 15u, nr2 = n1.r2 & 15u;
                            if (nr1 == r1 && (n1.op == IR_MOV_RR32 || n1.op == IR_MOVSXD_RR ||
                                              n1.op == IR_ADD_RR32 || n1.op == IR_SUB_RR32 ||
                                              n1.op == IR_AND_RR32 || n1.op == IR_OR_RR32 || n1.op == IR_XOR_RR32 ||
                                              n1.op == IR_ADD_RI32 || n1.op == IR_SUB_RI32 ||
                                              n1.op == IR_AND_RI32 || n1.op == IR_OR_RI32 || n1.op == IR_XOR_RI32)) {
                                ok32 = true;
                            } else if ((n1.op == IR_MOV_RR32 || n1.op == IR_MOVSXD_RR) && nr2 == r1) {
                                uint32_t j2 = j1 + 1u;
                                while (j2 < n && ops[j2].op == IR_NOP) j2++;
                                if (j2 < n) {
                                const IrOp& n2 = ops[j2];
                                if ((n2.flags & 0x31u) == 0u && (n2.r1 & 15u) == r1 &&
                                    (n2.op == IR_MOV_RI32 || n2.op == IR_MOV_RI64 ||
                                     ((n2.r2 & 15u) != r1 &&
                                      (n2.op == IR_MOV_RM64 || n2.op == IR_MOV_RM32 || n2.op == IR_MOVSXD_RM ||
                                       n2.op == IR_MOVZX_RM16 || n2.op == IR_MOVSX_RM16 ||
                                       n2.op == IR_MOVZX_RM8 || n2.op == IR_MOVSX_RM8)))) {
                                    ok32 = true;
                                }
                                }
                            }
                        }
                        if (ok32) {
                            uint8_t sh = (uint8_t)(__ffs((int)v32) - 1);
                            o.op = IR_SHL_I64; o.r2 = sh; o.imm = 0ULL;
                            kill_reg(r1);
                            cmp_k_valid = false;
                            continue;
                        }
                    }
                }
            }
            if (op == IR_AND_RR64 && r1 != RSP && r1 != RBP && !next_reads_flags(i)) {
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                if (k_ok[r2] && k_val[r2] == 0xFFFFFFFFULL) {
                    if ((zext32_mask & (1u << r1)) != 0u) { o.op = IR_NOP; continue; }
                    o.op = IR_MOV_RR32; o.r2 = r1; o.imm = 0ULL;
                    kill_reg(r1);
                    zext32_mask |= (uint16_t)(1u << r1);
                    cmp_k_valid = false;
                    continue;
                } else if (k_ok[r1] && k_val[r1] == 0xFFFFFFFFULL && r2 != RSP && r2 != RBP) {
                    o.op = IR_MOV_RR32; o.r2 = r2; o.imm = 0ULL;
                    bool src_z32 = ((zext32_mask & (1u << r2)) != 0u);
                    bool src_s32 = ((sext32_mask & (1u << r2)) != 0u);
                    kill_reg(r1);
                    if (src_z32) copy_of[r1] = r2;
                    zext32_mask |= (uint16_t)(1u << r1);
                    if (src_z32 && src_s32) sext32_mask |= (uint16_t)(1u << r1);
                    cmp_k_valid = false;
                    continue;
                }
            }
            if ((op == IR_ADD_RI32 || op == IR_SUB_RI32) &&
                r1 != RSP && r1 != RBP && k_ok[r1] && !next_reads_flags(i)) {
                uint32_t a = (uint32_t)k_val[r1], b = (uint32_t)o.imm;
                uint64_t nv = (uint64_t)((op == IR_ADD_RI32) ? (a + b) : (a - b));
                o.op = IR_MOV_RI32;
                o.r2 = 0;
                o.imm = nv;
                kill_reg(r1);
                k_ok[r1] = 1u;
                k_val[r1] = nv;
                zext32_mask |= (uint16_t)(1u << r1);
                if ((nv & 0x80000000ULL) == 0ULL) sext32_mask |= (uint16_t)(1u << r1);
                cmp_k_valid = false;
                continue;
            }
            if ((op == IR_SHL_I64 || op == IR_SHR_I64 || op == IR_SAR_I64) &&
                r1 != RSP && r1 != RBP && k_ok[r1] && !next_reads_flags(i)) {
                uint8_t sh = (uint8_t)(o.r2 & 63u);
                uint64_t nv = (op == IR_SHL_I64) ? (k_val[r1] << sh)
                            : (op == IR_SHR_I64) ? (k_val[r1] >> sh)
                                                 : (uint64_t)((int64_t)k_val[r1] >> sh);
                o.op = ((nv >> 32) == 0ULL) ? IR_MOV_RI32 : IR_MOV_RI64;
                o.r2 = 0;
                o.imm = nv;
                kill_reg(r1);
                k_ok[r1] = 1u;
                k_val[r1] = nv;
                if ((nv >> 32) == 0ULL) zext32_mask |= (uint16_t)(1u << r1);
                cmp_k_valid = false;
                continue;
            }
            if ((op == IR_ADD_RI64 || op == IR_SUB_RI64) && r1 != RSP && r1 != RBP) {
                int64_t imm32 = (int64_t)(int32_t)o.imm;
                if ((int64_t)o.imm == imm32) {
                    int64_t delta = (op == IR_ADD_RI64) ? imm32 : -imm32;
                    uint8_t nb = 0xFFu;
                    int64_t sum = 0;
                    if (lea_base[r1] != 0xFFu) {
                        nb = lea_base[r1];
                        sum = (int64_t)lea_disp[r1] + delta;
                    } else if (copy_of[r1] != 0xFFu) {
                        nb = copy_of[r1];
                        sum = delta;
                    }
                    bool has_k = (k_ok[r1] != 0u);
                    uint64_t new_kv = k_val[r1] + (uint64_t)delta;
                    if (has_k && !next_reads_flags(i)) {
                        o.op = ((new_kv >> 32) == 0ULL) ? IR_MOV_RI32 : IR_MOV_RI64;
                        o.r2 = 0;
                        o.imm = new_kv;
                        kill_reg(r1);
                        k_ok[r1] = 1u;
                        k_val[r1] = new_kv;
                        if ((new_kv >> 32) == 0ULL) zext32_mask |= (uint16_t)(1u << r1);
                        cmp_k_valid = false;
                        continue;
                    }
                    bool fold_lea = (lea_base[r1] != 0xFFu && !has_k && !next_reads_flags(i) &&
                                     nb != 0xFFu && nb != RSP && nb != RBP && nb != r1 &&
                                     sum >= -0x7FFF0000LL && sum <= 0x7FFF0000LL);
                    if (fold_lea) {
                        o.op = IR_LEA;
                        o.r1 = r1;
                        o.r2 = nb;
                        o.imm = (uint64_t)(int64_t)(int32_t)sum;
                    }
                    kill_reg(r1);
                    cmp_k_valid = false;
                    if (nb != 0xFFu && nb != r1 && sum >= -0x7FFF0000LL && sum <= 0x7FFF0000LL) {
                        lea_base[r1] = nb;
                        lea_disp[r1] = (int32_t)sum;
                    }
                    if (has_k) { k_ok[r1] = 1u; k_val[r1] = new_kv; }
                    continue;
                }
            }
            if (op == IR_ADD_RR64 && r1 != RSP && r1 != RBP && r2 != RSP && !next_reads_flags(i)) {
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                if (k_ok[r1] && k_ok[r2]) {
                    uint64_t nv = k_val[r1] + k_val[r2];
                    o.op = ((nv >> 32) == 0ULL) ? IR_MOV_RI32 : IR_MOV_RI64;
                    o.r2 = 0;
                    o.imm = nv;
                    kill_reg(r1);
                    k_ok[r1] = 1u;
                    k_val[r1] = nv;
                    if ((nv >> 32) == 0ULL) zext32_mask |= (uint16_t)(1u << r1);
                    cmp_k_valid = false;
                    continue;
                } else if (k_ok[r1] && !k_ok[r2]) {
                    uint8_t nb = (lea_base[r2] != 0xFFu) ? lea_base[r2] : r2;
                    int64_t sum = ((lea_base[r2] != 0xFFu) ? (int64_t)lea_disp[r2] : 0LL) + (int64_t)k_val[r1];
                    if (nb != RSP && sum >= -0x7FFF0000LL && sum <= 0x7FFF0000LL) {
                        o.op = IR_LEA;
                        o.r1 = r1;
                        o.r2 = nb;
                        o.imm = (uint64_t)(int64_t)(int32_t)sum;
                        kill_reg(r1);
                        cmp_k_valid = false;
                        if (nb != r1) { lea_base[r1] = nb; lea_disp[r1] = (int32_t)sum; }
                        continue;
                    }
                } else if (k_ok[r2] && !k_ok[r1]) {
                    uint8_t nb = (lea_base[r1] != 0xFFu) ? lea_base[r1] : ((copy_of[r1] != 0xFFu) ? copy_of[r1] : r1);
                    int64_t sum = ((lea_base[r1] != 0xFFu) ? (int64_t)lea_disp[r1] : 0LL) + (int64_t)k_val[r2];
                    if (nb != RSP && sum >= -0x7FFF0000LL && sum <= 0x7FFF0000LL) {
                        o.op = IR_LEA;
                        o.r1 = r1;
                        o.r2 = nb;
                        o.imm = (uint64_t)(int64_t)(int32_t)sum;
                        kill_reg(r1);
                        cmp_k_valid = false;
                        if (nb != r1) { lea_base[r1] = nb; lea_disp[r1] = (int32_t)sum; }
                        continue;
                    }
                }
            }
            if (is_rbp_mem_store(op)) {
                if (r1 != RBP && copy_of[r1] != 0xFFu) { o.r1 = copy_of[r1]; r1 = o.r1; }
                uint8_t sz = rbp_mem_op_size(op);
                if (op != IR_MOVSD_MX && op != IR_MOVSS_MX) {
                    if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                    else if (sz > 0u && sz <= 4u && trunc_of[r2] != 0xFFu && trunc_sz[r2] >= sz) {
                        o.r2 = trunc_of[r2]; r2 = o.r2;
                    }
                }
                uint8_t ext = (sz == 8u) ? 3u
                            : ((sz == 4u) ? (uint8_t)(((zext32_mask & (1u << r2)) ? 1u : 0u) |
                                                      ((sext32_mask & (1u << r2)) ? 2u : 0u))
                            : ((sz == 2u) ? (uint8_t)((zext16_mask & (1u << r2)) ? 1u : 0u)
                            : ((sz == 1u) ? (uint8_t)((zext8_mask  & (1u << r2)) ? 1u : 0u)
                                          : 0u)));
                if (r1 == RBP && disp < 0 && sz > 0u && op != IR_MOVSD_MX && op != IR_MOVSS_MX) {
                    // Wave 14B: Redundant store-back elimination — if [RBP, disp] ALREADY holds exact value of r2, delete store!
                    if ((o.flags & 0x30u) == 0u) {
                        bool same_stk = false;
                        for (int s = 0; s < nstk; s++) {
                            if (stk_sz[s] == sz && stk_disp[s] == disp) {
                                if (stk_reg[s] != 0xFFu && stk_reg[s] == r2) { same_stk = true; break; }
                                if (stk_k_ok[s] && k_ok[r2]) {
                                    uint64_t mask = (sz == 8u) ? ~0ULL : ((1ULL << (sz * 8u)) - 1ULL);
                                    if ((stk_k_val[s] & mask) == (k_val[r2] & mask)) { same_stk = true; break; }
                                }
                            }
                        }
                        if (same_stk) {
                            o.op = IR_NOP;
                            continue;
                        }
                    }
                    inv_stk_range(disp, disp + (int32_t)sz);
                    record_stk(disp, sz, r2, ext);
                    if (is_stk_escaped(disp, sz)) nmem = 0;
                } else if (r1 == RBP) {
                    nstk = 0;
                    for (int r = 0; r < 16; r++) { reg_stk_d[r] = 0; reg_stk_sz[r] = 0u; }
                    if (func_has_rbp_lea) nmem = 0;
                } else {
                    // Only invalidate escaped stack slots on a non-RBP store!
                    inv_stk_escaped();
                    // Preserve same-base non-overlapping [r1, off] entries (disjoint struct fields cannot alias!)
                    for (int m = 0; m < nmem; m++) {
                        if (mem_sz[m] == 0u) continue;
                        if (mem_base[m] != r1) {
                            mem_sz[m] = 0u;
                        } else {
                            int32_t a0 = mem_disp[m], a1 = a0 + (int32_t)mem_sz[m];
                            int32_t b0 = disp, b1 = disp + (int32_t)(sz ? sz : 8u);
                            if (a0 < b1 && b0 < a1) mem_sz[m] = 0u;
                        }
                    }
                    if (sz > 0u && op != IR_MOVSD_MX && op != IR_MOVSS_MX)
                        record_mem(r1, disp, sz, r2, ext);
                }
                continue;
            }
            if (is_rbp_mem_load_or_lea(op) && op != IR_LEA) {
                if (r2 != RBP && copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
                uint8_t sz = rbp_mem_op_size(op);
                bool forwarded = false;
                uint8_t want_ext = (op == IR_MOVSXD_RM || op == IR_MOVSX_RM16 || op == IR_MOVSX_RM8) ? 2u : 1u;
                auto try_fwd_entry = [&](uint8_t srcr, uint8_t sext) -> bool {
                    if (op == IR_MOV_RM64) {
                        if (r1 == srcr) { o.op = IR_NOP; return true; }
                        o.op = IR_MOV_RR64; o.r2 = srcr; o.imm = 0; return true;
                    } else if (op == IR_MOV_RM32) {
                        if ((sext & 1u) && r1 == srcr) { o.op = IR_NOP; return true; }
                        o.op = (sext & 1u) ? IR_MOV_RR64 : IR_MOV_RR32; o.r2 = srcr; o.imm = 0; return true;
                    } else if (op == IR_MOVSXD_RM) {
                        if ((sext & 2u) && r1 == srcr) { o.op = IR_NOP; return true; }
                        o.op = (sext & 2u) ? IR_MOV_RR64 : IR_MOVSXD_RR; o.r2 = srcr; o.imm = 0; return true;
                    } else if (op == IR_MOVZX_RM16) {
                        if ((sext & 1u) && r1 == srcr) { o.op = IR_NOP; return true; }
                        o.op = (sext & 1u) ? IR_MOV_RR64 : IR_MOVZX_RR16; o.r2 = srcr; o.imm = 0; return true;
                    } else if (op == IR_MOVSX_RM16) {
                        if ((sext & 2u) && r1 == srcr) { o.op = IR_NOP; return true; }
                        o.op = (sext & 2u) ? IR_MOV_RR64 : IR_MOVSX_RR16; o.r2 = srcr; o.imm = 0; return true;
                    } else if (op == IR_MOVZX_RM8) {
                        if ((sext & 1u) && r1 == srcr) { o.op = IR_NOP; return true; }
                        o.op = (sext & 1u) ? IR_MOV_RR64 : IR_MOVZX_RR8; o.r2 = srcr; o.imm = 0; return true;
                    } else if (op == IR_MOVSX_RM8) {
                        if ((sext & 2u) && r1 == srcr) { o.op = IR_NOP; return true; }
                        o.op = (sext & 2u) ? IR_MOV_RR64 : IR_MOVSX_RR8; o.r2 = srcr; o.imm = 0; return true;
                    }
                    return false;
                };
                bool k_forwarded = false;
                uint64_t k_fwd_val = 0ULL;
                if (r2 == RBP && disp < 0 && sz > 0u && op != IR_MOVSD_XM && op != IR_MOVSS_XM) {
                    auto try_stk_fwd_at = [&](int32_t d_q) {
                        for (int s = 0; s < nstk; s++) {
                            if (stk_sz[s] >= sz && stk_disp[s] == d_q && stk_reg[s] != 0xFFu) {
                                uint8_t use_ext = (stk_sz[s] == sz) ? stk_ext[s] : 0u;
                                if (try_fwd_entry(stk_reg[s], use_ext)) { forwarded = true; return; }
                            }
                        }
                        for (int s = 0; s < nstk; s++) {
                            if (stk_sz[s] >= sz && stk_disp[s] == d_q && stk_k_ok[s]) {
                                uint64_t sv = stk_k_val[s];
                                if      (op == IR_MOV_RM64)   { k_fwd_val = sv; k_forwarded = true; }
                                else if (op == IR_MOV_RM32)   { k_fwd_val = (uint64_t)(uint32_t)sv; k_forwarded = true; }
                                else if (op == IR_MOVSXD_RM)  { k_fwd_val = (uint64_t)(int64_t)(int32_t)(uint32_t)sv; k_forwarded = true; }
                                else if (op == IR_MOVZX_RM16) { k_fwd_val = (uint64_t)(uint16_t)sv; k_forwarded = true; }
                                else if (op == IR_MOVSX_RM16) { k_fwd_val = (uint64_t)(int64_t)(int16_t)(uint16_t)sv; k_forwarded = true; }
                                else if (op == IR_MOVZX_RM8)  { k_fwd_val = (uint64_t)(uint8_t)sv; k_forwarded = true; }
                                else if (op == IR_MOVSX_RM8)  { k_fwd_val = (uint64_t)(int64_t)(int8_t)(uint8_t)sv; k_forwarded = true; }
                                if (k_forwarded) return;
                            }
                        }
                    };
                    try_stk_fwd_at(disp);
                    // Wave 29: Stack-slot copy forwarding (eliminates arg-staging / temp stack-to-stack copies!)
                    if (!forwarded && !k_forwarded) {
                        for (int s = 0; s < nstk; s++) {
                            if (stk_sz[s] >= sz && stk_disp[s] == disp && stk_alias_d[s] < 0 && stk_alias_sz[s] >= sz) {
                                disp = stk_alias_d[s];
                                o.imm = (uint64_t)(int64_t)disp;
                                try_stk_fwd_at(disp);
                                break;
                            }
                        }
                    }
                } else if (r2 != RBP && r2 != RSP && sz > 0u && op != IR_MOVSD_XM && op != IR_MOVSS_XM) {
                    for (int m = 0; m < nmem; m++) {
                        if (mem_sz[m] >= sz && mem_base[m] == r2 && mem_disp[m] == disp) {
                            uint8_t use_ext = (mem_sz[m] == sz) ? mem_ext[m] : 0u;
                            if (try_fwd_entry(mem_reg[m], use_ext)) { forwarded = true; break; }
                        }
                    }
                }
                if (k_forwarded) {
                    o.op = ((k_fwd_val >> 32) == 0ULL) ? IR_MOV_RI32 : IR_MOV_RI64;
                    o.r2 = 0;
                    o.imm = k_fwd_val;
                    kill_reg(r1);
                    if (r1 != RSP && r1 != RBP) { k_ok[r1] = 1u; k_val[r1] = k_fwd_val; }
                    if ((k_fwd_val >> 32) == 0ULL) zext32_mask |= (uint16_t)(1u << r1);
                    if ((k_fwd_val >> 8) == 0ULL)  zext8_mask  |= (uint16_t)(1u << r1);
                    if ((k_fwd_val >> 16) == 0ULL) zext16_mask |= (uint16_t)(1u << r1);
                    if ((uint64_t)(int64_t)(int32_t)k_fwd_val == k_fwd_val) sext32_mask |= (uint16_t)(1u << r1);
                    record_stk(disp, sz, r1, want_ext);
                    continue;
                }
                if (forwarded) {
                    if (o.op != IR_NOP) {
                        uint8_t srcr = o.r2 & 15u;
                        kill_reg(r1);
                        if (o.op == IR_MOV_RR64 && r1 != RSP && r1 != RBP && srcr != RSP && srcr != RBP)
                            copy_of[r1] = srcr;
                        if (want_ext == 1u && sz <= 4u) zext32_mask |= (uint16_t)(1u << r1);
                        if (want_ext == 1u && sz == 1u) zext8_mask  |= (uint16_t)(1u << r1);
                        if (want_ext == 1u && sz <= 2u) zext16_mask |= (uint16_t)(1u << r1);
                        if (want_ext == 2u || (want_ext == 1u && sz <= 2u)) sext32_mask |= (uint16_t)(1u << r1);
                        if (r2 == RBP && disp < 0) {
                            record_stk(disp, sz, r1, want_ext);
                            if (r1 != RSP && r1 != RBP) { reg_stk_d[r1] = disp; reg_stk_sz[r1] = sz; }
                        } else if (r2 != RBP && r2 != RSP && r1 != r2) {
                            record_mem(r2, disp, sz, r1, want_ext);
                        }
                    }
                    continue;
                }
                if (op != IR_MOVSD_XM && op != IR_MOVSS_XM) {
                    kill_reg(r1);
                    if (op == IR_MOV_RM32 || op == IR_MOVZX_RM16 || op == IR_MOVZX_RM8)
                        zext32_mask |= (uint16_t)(1u << r1);
                    if (op == IR_MOVZX_RM8)  zext8_mask  |= (uint16_t)(1u << r1);
                    if (op == IR_MOVZX_RM8 || op == IR_MOVZX_RM16) zext16_mask |= (uint16_t)(1u << r1);
                    if (op == IR_MOVSXD_RM || op == IR_MOVSX_RM16 || op == IR_MOVSX_RM8 ||
                        op == IR_MOVZX_RM16 || op == IR_MOVZX_RM8)
                        sext32_mask |= (uint16_t)(1u << r1);
                    if (r2 == RBP && disp < 0 && sz > 0u) {
                        record_stk(disp, sz, r1, want_ext);
                        if (r1 != RSP && r1 != RBP) { reg_stk_d[r1] = disp; reg_stk_sz[r1] = sz; }
                    } else if (r2 != RBP && r2 != RSP && sz > 0u && r1 != r2) {
                        record_mem(r2, disp, sz, r1, want_ext);
                    }
                }
                continue;
            }
            if (op == IR_VLD128) {
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2 & 15u; }
                int32_t d128 = (int32_t)(int64_t)o.imm;
                bool is_rbp128 = (r2 == RBP);
                if (!is_rbp128 && lea_base[r2] == RBP) { is_rbp128 = true; d128 += lea_disp[r2]; }
                if (is_rbp128 && v128_valid && v128_xreg == o.r1 && v128_disp == d128) {
                    o.op = IR_NOP;
                    continue;
                }
                if (v128_valid && v128_xreg == o.r1) v128_valid = false;
                continue;
            }
            if (op == IR_PUSH) {
                if (copy_of[r1] != 0xFFu && copy_of[r1] != RSP) { o.r1 = copy_of[r1]; r1 = o.r1 & 15u; }
                cmp_k_valid = false;
                continue;
            }
            if (op == IR_VST128) {
                if (copy_of[r1] != 0xFFu) { o.r1 = copy_of[r1]; r1 = o.r1 & 15u; }
                int32_t d128 = (int32_t)(int64_t)o.imm;
                bool is_rbp128 = (r1 == RBP);
                if (!is_rbp128 && lea_base[r1] == RBP) { is_rbp128 = true; d128 += lea_disp[r1]; }
                if (is_rbp128) {
                    // Exact 16-byte overlap invalidation for direct [RBP, d128..d128+16) store
                    inv_stk_range(d128, d128 + 16);
                    if (is_stk_escaped(d128, 16u)) nmem = 0;
                } else {
                    inv_stk_escaped();
                    nmem = 0;
                }
                if (is_rbp128 && d128 < 0) {
                    v128_valid = true;
                    v128_xreg  = o.r2;
                    v128_disp  = d128;
                } else {
                    v128_valid = false;
                }
                continue;
            }
            if ((op >= IR_MOVSD_RR && op <= IR_CVTTSS2SI64) || (op >= IR_VDUP8 && op <= IR_VHADD_I32)) {
                v128_valid = false;
            }

            // Copy-propagate read-only operands into 2-reg ALU/extend ops
            if (op == IR_ADD_RR64 || op == IR_SUB_RR64 || op == IR_AND_RR64 || op == IR_OR_RR64 ||
                op == IR_XOR_RR64 || op == IR_IMUL_RR64 || op == IR_ADD_RR32 || op == IR_SUB_RR32 ||
                op == IR_AND_RR32 || op == IR_OR_RR32 || op == IR_XOR_RR32 || op == IR_IMUL_RR32 ||
                op == IR_MOVSXD_RR || op == IR_MOVZX_RR16 || op == IR_MOVSX_RR16 ||
                op == IR_MOVZX_RR8 || op == IR_MOVSX_RR8) {
                if (copy_of[r2] != 0xFFu) { o.r2 = copy_of[r2]; r2 = o.r2; }
            }

            // Wave 14A: Algebraic identity folding with known constant 0 / 1 (e.g. `0 ^ x -> x`, `x + 0 -> x`, `x * 1 -> x`)
            if ((op == IR_XOR_RR64 || op == IR_OR_RR64 || op == IR_ADD_RR64 || op == IR_SUB_RR64 ||
                 op == IR_AND_RR64 || op == IR_IMUL_RR64 ||
                 op == IR_XOR_RR32 || op == IR_OR_RR32 || op == IR_ADD_RR32 || op == IR_SUB_RR32 ||
                 op == IR_AND_RR32 || op == IR_IMUL_RR32 ||
                 op == IR_XOR_RI64 || op == IR_OR_RI64 || op == IR_ADD_RI64 || op == IR_SUB_RI64 ||
                 op == IR_XOR_RI32 || op == IR_OR_RI32 || op == IR_ADD_RI32 || op == IR_SUB_RI32) &&
                r1 != RSP && r1 != RBP) {
                uint32_t nxt = i + 1u;
                while (nxt < n && ops[nxt].op == IR_NOP && !is_tgt(nxt)) nxt++;
                bool fl_used = (nxt < n && !is_tgt(nxt) && (ops[nxt].op == IR_JCC || ops[nxt].op == IR_SETCC));
                if (!fl_used) {
                    bool is32 = (op == IR_XOR_RR32 || op == IR_OR_RR32 || op == IR_ADD_RR32 || op == IR_SUB_RR32 ||
                                 op == IR_AND_RR32 || op == IR_IMUL_RR32 ||
                                 op == IR_XOR_RI32 || op == IR_OR_RI32 || op == IR_ADD_RI32 || op == IR_SUB_RI32);
                    bool is_ri = (op == IR_XOR_RI64 || op == IR_OR_RI64 || op == IR_ADD_RI64 || op == IR_SUB_RI64 ||
                                  op == IR_XOR_RI32 || op == IR_OR_RI32 || op == IR_ADD_RI32 || op == IR_SUB_RI32);
                    if (is_ri) {
                        uint64_t iv = is32 ? (uint64_t)(uint32_t)o.imm : o.imm;
                        if (iv == 0ULL) {
                            if (!is32 || (zext32_mask & (1u << r1)) != 0u) {
                                o.op = IR_NOP;
                                continue;
                            } else {
                                o.op = IR_MOV_RR32; o.r2 = r1; o.imm = 0ULL;
                                kill_reg(r1); zext32_mask |= (uint16_t)(1u << r1);
                                cmp_k_valid = false;
                                continue;
                            }
                        }
                    } else {
                        uint64_t v1 = is32 ? (uint64_t)(uint32_t)k_val[r1] : k_val[r1];
                        uint64_t v2 = is32 ? (uint64_t)(uint32_t)k_val[r2] : k_val[r2];
                        bool k1_0 = (k_ok[r1] != 0u && v1 == 0ULL);
                        bool k2_0 = (k_ok[r2] != 0u && v2 == 0ULL);
                        bool k1_1 = (k_ok[r1] != 0u && v1 == 1ULL);
                        bool k2_1 = (k_ok[r2] != 0u && v2 == 1ULL);
                        bool is_add_or_xor = (op == IR_XOR_RR64 || op == IR_OR_RR64 || op == IR_ADD_RR64 ||
                                              op == IR_XOR_RR32 || op == IR_OR_RR32 || op == IR_ADD_RR32);
                        bool is_sub  = (op == IR_SUB_RR64  || op == IR_SUB_RR32);
                        bool is_and  = (op == IR_AND_RR64  || op == IR_AND_RR32);
                        bool is_imul = (op == IR_IMUL_RR64 || op == IR_IMUL_RR32);
                        if (((is_add_or_xor || is_sub) && k2_0) || (is_imul && k2_1)) {
                            if (!is32 || (zext32_mask & (1u << r1)) != 0u) {
                                o.op = IR_NOP;
                                continue;
                            } else {
                                o.op = IR_MOV_RR32; o.r2 = r1; o.imm = 0ULL;
                                kill_reg(r1); zext32_mask |= (uint16_t)(1u << r1);
                                cmp_k_valid = false;
                                continue;
                            }
                        } else if ((is_add_or_xor && k1_0) || (is_imul && k1_1)) {
                            bool src_z8  = ((zext8_mask  & (1u << r2)) != 0u);
                            bool src_z16 = ((zext16_mask & (1u << r2)) != 0u);
                            bool src_z32 = ((zext32_mask & (1u << r2)) != 0u);
                            bool src_s32 = ((sext32_mask & (1u << r2)) != 0u);
                            bool src_k   = (k_ok[r2] != 0u);
                            uint64_t src_kv = is32 ? (uint64_t)(uint32_t)k_val[r2] : k_val[r2];
                            o.op = is32 ? IR_MOV_RR32 : IR_MOV_RR64;
                            o.r1 = r1; o.r2 = r2; o.imm = 0ULL;
                            kill_reg(r1);
                            if (!is32 && r2 != RSP && r2 != RBP) copy_of[r1] = r2;
                            if (is32 || src_z32) zext32_mask |= (uint16_t)(1u << r1);
                            if (src_z8)  zext8_mask  |= (uint16_t)(1u << r1);
                            if (src_z16) zext16_mask |= (uint16_t)(1u << r1);
                            if (!is32 && src_s32) sext32_mask |= (uint16_t)(1u << r1);
                            if (src_k) {
                                k_ok[r1] = 1u; k_val[r1] = src_kv;
                                if (src_kv <= 0xFFULL) zext8_mask |= (uint16_t)(1u << r1);
                                if (src_kv <= 0xFFFFULL) zext16_mask |= (uint16_t)(1u << r1);
                                if ((uint64_t)(int64_t)(int32_t)src_kv == src_kv) sext32_mask |= (uint16_t)(1u << r1);
                            }
                            cmp_k_valid = false;
                            continue;
                        } else if ((is_and || is_imul) && (k1_0 || k2_0)) {
                            o.op = IR_MOV_RI32; o.r1 = r1; o.r2 = 0u; o.imm = 0ULL;
                            kill_reg(r1);
                            k_ok[r1] = 1u; k_val[r1] = 0ULL;
                            zext8_mask  |= (uint16_t)(1u << r1);
                            zext16_mask |= (uint16_t)(1u << r1);
                            zext32_mask |= (uint16_t)(1u << r1);
                            sext32_mask |= (uint16_t)(1u << r1);
                            cmp_k_valid = false;
                            continue;
                        } else if (k_ok[r2] != 0u && !k_ok[r1]) {
                            // Wave 20: Fold 2-reg ALU with known constant RHS into immediate form
                            if (op == IR_ADD_RR64 || op == IR_SUB_RR64 || op == IR_ADD_RR32 || op == IR_SUB_RR32) {
                                int64_t sv = is32 ? (int64_t)(int32_t)(uint32_t)v2 : (int64_t)v2;
                                if (sv >= -4095LL && sv <= 4095LL) {
                                    if      (op == IR_ADD_RR64) o.op = IR_ADD_RI64;
                                    else if (op == IR_SUB_RR64) o.op = IR_SUB_RI64;
                                    else if (op == IR_ADD_RR32) o.op = IR_ADD_RI32;
                                    else                        o.op = IR_SUB_RI32;
                                    o.r2 = 0u; o.imm = (uint64_t)(int64_t)(int32_t)sv;
                                    op = o.op; r2 = 0u;
                                }
                            } else if (op == IR_AND_RR32 || op == IR_OR_RR32 || op == IR_XOR_RR32) {
                                uint32_t m32 = (uint32_t)v2;
                                if (m32 != 0u && m32 != 0xFFFFFFFFu && (((m32 & (m32 + 1u)) == 0u) || ((m32 & (m32 - 1u)) == 0u))) {
                                    o.op = (op == IR_AND_RR32) ? IR_AND_RI32 : ((op == IR_OR_RR32) ? IR_OR_RI32 : IR_XOR_RI32);
                                    o.r2 = 0u; o.imm = (uint64_t)m32;
                                    op = o.op; r2 = 0u;
                                }
                            } else if (op == IR_AND_RR64 || op == IR_OR_RR64 || op == IR_XOR_RR64) {
                                if ((uint64_t)(int64_t)(int32_t)v2 == v2 && v2 != 0ULL && v2 != ~0ULL &&
                                    (((v2 & (v2 + 1ULL)) == 0ULL) || ((v2 & (v2 - 1ULL)) == 0ULL))) {
                                    o.op = (op == IR_AND_RR64) ? IR_AND_RI64 : ((op == IR_OR_RR64) ? IR_OR_RI64 : IR_XOR_RI64);
                                    o.r2 = 0u; o.imm = v2;
                                    op = o.op; r2 = 0u;
                                }
                            }
                        }
                    }
                }
            }

            // Wave 13B: Eliminate redundant `& 63` (64-bit) / `& 31` (32-bit) shift-count masks!
            // Both x86-64 (SHL/SHR/SAR CL) and AArch64 (LSLV/LSRV/ASRV) hardware-mask shift counts by 63/31.
            if (r1 == RCX &&
                (op == IR_AND_RI32 || op == IR_AND_RI64 || op == IR_AND_RR32 || op == IR_AND_RR64)) {
                uint64_t mask_v = 0ULL;
                uint8_t var_reg = 0xFFu; // 0xFFu means r1 itself holds the variable
                if (op == IR_AND_RI32 || op == IR_AND_RI64) {
                    mask_v = o.imm;
                } else if (k_ok[r2] && (k_val[r2] == 63ULL || k_val[r2] == 31ULL)) {
                    mask_v = k_val[r2];
                } else if (k_ok[r1] && (k_val[r1] == 63ULL || k_val[r1] == 31ULL)) {
                    mask_v = k_val[r1];
                    var_reg = r2;
                }
                if (mask_v == 63ULL || mask_v == 31ULL) {
                    bool is_64m = (mask_v == 63ULL);
                    uint32_t s1 = i + 1u;
                    while (s1 < n && ops[s1].op == IR_NOP && !is_tgt(s1)) s1++;
                    if (s1 < n && !is_tgt(s1)) {
                        uint8_t sop = ops[s1].op;
                        bool match_sh = is_64m
                            ? (sop == IR_SHL_CL64 || sop == IR_SHR_CL64 || sop == IR_SAR_CL64)
                            : (sop == IR_SHL_CL32 || sop == IR_SHR_CL32 || sop == IR_SAR_CL32);
                        if (match_sh && (ops[s1].r1 & 15u) != RCX) {
                            bool rcx_dead = false;
                            for (uint32_t j = s1 + 1u; j < n && j < s1 + 16u; j++) {
                                if (is_tgt(j)) break;
                                uint8_t jop = ops[j].op;
                                if (jop == IR_NOP) continue;
                                if (jop == IR_RET || jop == IR_LEAVE) { rcx_dead = true; break; }
                                if (is_barrier_or_cf(jop) || jop == IR_CALL_SYM || jop == IR_CALL_R64 || jop == IR_JCC) break;
                                if (op_read_gprs_exact(ops[j]) & (1u << RCX)) break;
                                if (op_written_gprs(ops[j]) & (1u << RCX)) { rcx_dead = true; break; }
                            }
                            if (rcx_dead) {
                                if (var_reg == 0xFFu) {
                                    o.op = IR_NOP;
                                    continue;
                                } else {
                                    o.op = IR_MOV_RR32;
                                    o.r1 = RCX;
                                    o.r2 = var_reg;
                                    o.imm = 0ULL;
                                    kill_reg(RCX);
                                    zext32_mask |= (uint16_t)(1u << RCX);
                                    cmp_k_valid = false;
                                    continue;
                                }
                            }
                        }
                    }
                }
            }

            bool was_z32 = ((zext32_mask & (1u << r1)) != 0u);
            bool was_z16 = ((zext16_mask & (1u << r1)) != 0u);
            bool was_z8  = ((zext8_mask  & (1u << r1)) != 0u);
            uint16_t wg = op_written_gprs(o);
            for (int r = 0; r < 16; r++) if (wg & (1u << r)) kill_reg((uint8_t)r);
            if (r1 != r2 && r1 != RSP && r1 != RBP && r2 != RSP && r2 != RBP) {
                if (op == IR_MOVSXD_RR) { trunc_of[r1] = r2; trunc_sz[r1] = 4u; }
                else if (op == IR_MOVZX_RR16 || op == IR_MOVSX_RR16) { trunc_of[r1] = r2; trunc_sz[r1] = 2u; }
                else if (op == IR_MOVZX_RR8  || op == IR_MOVSX_RR8)  { trunc_of[r1] = r2; trunc_sz[r1] = 1u; }
            }
            if (op == IR_ADD_RR32 || op == IR_SUB_RR32 || op == IR_AND_RR32 || op == IR_OR_RR32 ||
                op == IR_XOR_RR32 || op == IR_IMUL_RR32 || op == IR_ADD_RI32 || op == IR_SUB_RI32 ||
                op == IR_AND_RI32 || op == IR_OR_RI32 || op == IR_XOR_RI32 || op == IR_NEG32 ||
                op == IR_NOT32 || op == IR_SHL_CL32 || op == IR_SHR_CL32 || op == IR_SAR_CL32 ||
                op == IR_MOVZX_RR8 || op == IR_MOVZX_RR16 || op == IR_BSWAP32 || op == IR_BSR32 ||
                op == IR_BSF32 || op == IR_BSR64 || op == IR_BSF64 ||
                op == IR_POPCNT32 || op == IR_POPCNT64 || op == IR_VHADD_I32 ||
                (op == IR_AND_RI64 && (o.imm >> 32) == 0ULL)) {
                zext32_mask |= (uint16_t)(1u << r1);
            } else if (op == IR_SHR_I64) {
                uint8_t sh = (uint8_t)(o.r2 & 63u);
                if (was_z32 || sh >= 32u) zext32_mask |= (uint16_t)(1u << r1);
                if (was_z16 || sh >= 48u) zext16_mask |= (uint16_t)(1u << r1);
                if (was_z8  || sh >= 56u) zext8_mask  |= (uint16_t)(1u << r1);
                if (sh >= 33u || (was_z32 && sh >= 1u)) sext32_mask |= (uint16_t)(1u << r1);
            } else if (op == IR_SETCC) {
                zext32_mask |= (uint16_t)(1u << r2);
                sext32_mask |= (uint16_t)(1u << r2);
            }
            if (op == IR_MOVSXD_RR || op == IR_MOVSX_RR8 || op == IR_MOVSX_RR16 ||
                op == IR_MOVZX_RR8 || op == IR_MOVZX_RR16 || op == IR_POPCNT32 || op == IR_POPCNT64 ||
                op == IR_BSR32 || op == IR_BSF32 || op == IR_BSR64 || op == IR_BSF64 ||
                (op == IR_AND_RI32 && (o.imm & 0x80000000ULL) == 0ULL) ||
                (op == IR_AND_RI64 && o.imm <= 0x7FFFFFFFULL)) {
                sext32_mask |= (uint16_t)(1u << r1);
            }
            if (op == IR_MOVZX_RR8 || op == IR_BSR32 || op == IR_BSF32 || op == IR_BSR64 || op == IR_BSF64 ||
                op == IR_POPCNT32 || op == IR_POPCNT64 ||
                ((op == IR_AND_RI32 || op == IR_AND_RI64) && o.imm <= 0xFFULL)) {
                zext8_mask  |= (uint16_t)(1u << r1);
                zext16_mask |= (uint16_t)(1u << r1);
            } else if (op == IR_MOVZX_RR16 || ((op == IR_AND_RI32 || op == IR_AND_RI64) && o.imm <= 0xFFFFULL)) {
                zext16_mask |= (uint16_t)(1u << r1);
            } else if (op == IR_SETCC) {
                zext8_mask  |= (uint16_t)(1u << r2);
                zext16_mask |= (uint16_t)(1u << r2);
            }
            cmp_k_valid = false;
        }

        // Wave 15D: Single-predecessor copy & [RBP,-d] store->load forwarding across branches
        // Eliminates `mov rA, rB; test/cmp; jcc L; ... L: mov rB, rA` AND
        // `mov [rbp-d], rB; test/cmp; jcc L; ... L: mov rB, [rbp-d]` (e.g. ZSTD_count 8-byte hot loop!)
        // so run_local_dce() / Pass D can then kill the dead copy/store inside the hot loop!
        if (n <= 8192u) {
            for (uint32_t j = 3u; j < n; j++) {
                uint8_t jop = ops[j].op;
                if (jop != IR_JCC && jop != IR_JMP) continue;
                uint32_t t = (uint32_t)ops[j].imm;
                if (t < 4u || t >= n) continue;
                uint32_t t0 = t;
                while (t0 < n && ops[t0].op == IR_NOP) t0++;
                if (t0 >= n || (ops[t0].flags & 0x30u) != 0u) continue;
                uint8_t top = ops[t0].op;
                bool is_rr64 = (top == IR_MOV_RR64);
                bool is_rm64 = (top == IR_MOV_RM64 && (ops[t0].r2 & 15u) == RBP && (int32_t)(int64_t)ops[t0].imm < 0);
                bool is_rm32 = (top == IR_MOV_RM32 && (ops[t0].r2 & 15u) == RBP && (int32_t)(int64_t)ops[t0].imm < 0);
                if (!is_rr64 && !is_rm64 && !is_rm32) continue;
                uint8_t td = ops[t0].r1 & 15u;
                uint8_t ts = ops[t0].r2 & 15u;
                int32_t tdisp = (int32_t)(int64_t)ops[t0].imm;
                if (is_rr64 && td == ts) continue;
                // Ensure no fallthrough into t (prev non-NOP op must be unconditional terminator)
                uint32_t prev = t - 1u;
                while (prev > 3u && ops[prev].op == IR_NOP) prev--;
                uint8_t pop = ops[prev].op;
                if (pop != IR_JMP && pop != IR_RET && pop != IR_UD2) continue;
                // Scan backward up to 6 non-NOP ops before j for matching copy or [RBP, tdisp] store
                int32_t k_src = -1;
                uint8_t src_b = 0xFFu;
                int scanned = 0;
                uint16_t clob = 0u;
                for (int32_t k = (int32_t)j - 1; k >= 3 && scanned < 6; k--) {
                    uint8_t kop = ops[k].op;
                    if (kop == IR_NOP) continue;
                    scanned++;
                    if (is_rr64 && kop == IR_MOV_RR64 && (ops[k].flags & 0x30u) == 0u &&
                        (ops[k].r1 & 15u) == ts) {
                        uint8_t rb = ops[k].r2 & 15u;
                        if ((clob & ((1u << ts) | (1u << rb))) == 0u && rb != RSP && rb != RBP) {
                            k_src = k;
                            src_b = rb;
                        }
                        break;
                    }
                    if (!is_rr64 &&
                        ((is_rm64 && kop == IR_MOV_MR64) || (is_rm32 && kop == IR_MOV_MR32)) &&
                        (ops[k].flags & 0x30u) == 0u &&
                        (ops[k].r1 & 15u) == RBP && (int32_t)(int64_t)ops[k].imm == tdisp) {
                        uint8_t rb = ops[k].r2 & 15u;
                        if ((clob & (1u << rb)) == 0u && rb != RSP && rb != RBP) {
                            k_src = k;
                            src_b = rb;
                        }
                        break;
                    }
                    if (is_barrier_or_cf(kop) || is_tgt((uint32_t)k)) break;
                    if (!is_rr64 && (is_rbp_mem_store(kop) || kop == IR_VST128 || kop == IR_REP_MOVSB || kop == IR_REP_STOSB)) {
                        // Any intervening store might alias [RBP, tdisp] (unless non-overlapping RBP store)
                        if (is_rbp_mem_store(kop) && (ops[k].r1 & 15u) == RBP) {
                            int32_t kd = (int32_t)(int64_t)ops[k].imm;
                            int32_t ksz = (int32_t)rbp_mem_op_size(kop);
                            int32_t tsz = is_rm64 ? 8 : 4;
                            if (kd < tdisp + tsz && tdisp < kd + ksz) break;
                        } else {
                            break;
                        }
                    }
                    clob |= op_written_gprs(ops[k]);
                    if (is_rr64 && (clob & (1u << ts))) break;
                }
                if (k_src < 0 || src_b == 0xFFu) continue;
                // Verify j is the ONLY branch targeting [t..t0]
                bool unique_pred = true;
                for (uint32_t q = 3u; q < n; q++) {
                    if (q == j) continue;
                    uint8_t qop = ops[q].op;
                    if (qop == IR_INLINE_ASM || qop == IR_RAW_BYTES || qop == IR_CLABEL) { unique_pred = false; break; }
                    if (is_branch_target_op(qop)) {
                        uint32_t qt = (uint32_t)ops[q].imm;
                        if (qt >= t && qt <= t0) { unique_pred = false; break; }
                    }
                }
                if (!unique_pred) continue;
                if (is_rr64) {
                    if (td == src_b) ops[t0].op = IR_NOP;
                    else ops[t0].r2 = src_b;
                } else if (is_rm64) {
                    if (td == src_b) {
                        ops[t0].op = IR_NOP;
                    } else {
                        ops[t0].op = IR_MOV_RR64;
                        ops[t0].r2 = src_b;
                        ops[t0].imm = 0ULL;
                    }
                } else {
                    // is_rm32: IR_MOV_RR32 zero-extends 32->64 bit-identically to IR_MOV_RM32
                    ops[t0].op = IR_MOV_RR32;
                    ops[t0].r2 = src_b;
                    ops[t0].imm = 0ULL;
                }
            }
        }

        bool dce_hit = run_local_dce();

        // Pass D (Wave 10A): Dead non-escaped [RBP, -off] store elimination with per-slot IR_LEA escape analysis!
        bool has_rbp_escape = false;
        int32_t r_disp[128];
        uint8_t r_sz[128];
        int nr_slots = 0;
        int32_t lea_d[64];
        int32_t lea_sp[64];
        int n_leas = 0;
        bool too_many_r = false;
        for (uint32_t i = 3u; i < n; i++) {
            const IrOp& o = ops[i];
            if (o.op == IR_NOP) continue;
            if (o.op == IR_MOV_RR64 && (o.r2 & 15u) == RBP) { has_rbp_escape = true; break; }
            if (o.op == IR_INLINE_ASM || o.op == IR_RAW_BYTES) { has_rbp_escape = true; break; }
            if (o.op == IR_LEA && (o.r2 & 15u) == RBP) {
                int32_t d = (int32_t)(int64_t)o.imm;
                if (d < 0) {
                    int32_t sp = o.aux ? (int32_t)o.aux : 1024;
                    bool found = false;
                    for (int k = 0; k < n_leas; k++) {
                        if (lea_d[k] == d) {
                            if (sp > lea_sp[k]) lea_sp[k] = sp;
                            found = true; break;
                        }
                    }
                    if (!found) {
                        if (n_leas < 64) { lea_d[n_leas] = d; lea_sp[n_leas] = sp; n_leas++; }
                        else { has_rbp_escape = true; break; }
                    }
                }
                continue;
            }
            if (o.op == IR_VLD128 && (o.r2 & 15u) == RBP) {
                int32_t d = (int32_t)(int64_t)o.imm;
                if (d < 0) {
                    bool found = false;
                    for (int k = 0; k < nr_slots; k++) {
                        if (r_disp[k] == d && r_sz[k] >= 16u) { found = true; break; }
                    }
                    if (!found) {
                        if (nr_slots < 128) { r_disp[nr_slots] = d; r_sz[nr_slots] = 16u; nr_slots++; }
                        else { too_many_r = true; break; }
                    }
                }
                continue;
            }
            if (is_rbp_mem_load_or_lea(o.op) && o.op != IR_LEA && (o.r2 & 15u) == RBP) {
                int32_t d = (int32_t)(int64_t)o.imm;
                uint8_t sz = rbp_mem_op_size(o.op);
                if (d < 0 && sz > 0u) {
                    bool found = false;
                    for (int k = 0; k < nr_slots; k++) {
                        if (r_disp[k] == d && r_sz[k] >= sz) { found = true; break; }
                    }
                    if (!found) {
                        if (nr_slots < 128) { r_disp[nr_slots] = d; r_sz[nr_slots] = sz; nr_slots++; }
                        else { too_many_r = true; break; }
                    }
                }
            }
        }
        bool killed_any = false;
        if (!has_rbp_escape && !too_many_r) {
            for (uint32_t i = 3u; i < n; i++) {
                IrOp& o = ops[i];
                if (is_rbp_mem_store(o.op) && (o.r1 & 15u) == RBP) {
                    int32_t d = (int32_t)(int64_t)o.imm;
                    uint8_t sz = rbp_mem_op_size(o.op);
                    if (d < 0 && sz > 0u) {
                        bool read_ov = false;
                        for (int k = 0; k < nr_slots; k++) {
                            if (d < r_disp[k] + (int32_t)r_sz[k] && r_disp[k] < d + (int32_t)sz) {
                                read_ov = true; break;
                            }
                        }
                        if (!read_ov) {
                            for (int k = 0; k < n_leas; k++) {
                                if (d < lea_d[k] + lea_sp[k] && lea_d[k] < d + (int32_t)sz) {
                                    read_ov = true; break;
                                }
                            }
                        }
                        if (!read_ov) { o.op = IR_NOP; killed_any = true; }
                    }
                }
            }
            if (killed_any) run_local_dce();

            // Pass D5 (Wave 12B): Intra-block dead stack-slot store elimination.
            // Kills earlier [RBP, -d] stores overwritten in the same basic block without
            // an intervening load, address-taking LEA, call, or barrier.
            bool killed_d5 = false;
            int32_t  p_disp[32];
            uint8_t  p_sz[32];
            uint32_t p_idx[32];
            int      npend = 0;
            for (uint32_t i = 3u; i < n; i++) {
                if (is_tgt(i)) npend = 0;
                const IrOp& o = ops[i];
                uint8_t op = o.op;
                if (op == IR_NOP) continue;
                if (is_barrier_or_cf(op) || op == IR_CALL_SYM || op == IR_CALL_R64 ||
                    op == IR_INLINE_ASM || op == IR_RAW_BYTES || op == IR_ASM_BARRIER ||
                    op == IR_REP_MOVSB || op == IR_REP_STOSB || (o.flags & 0x30u) != 0u) {
                    npend = 0;
                    continue;
                }
                if (is_rbp_mem_store(op) && (o.r1 & 15u) == RBP) {
                    int32_t d = (int32_t)(int64_t)o.imm;
                    uint8_t sz = rbp_mem_op_size(op);
                    if (d < 0 && sz > 0u) {
                        bool esc = false;
                        for (int k = 0; k < n_leas; k++) {
                            if (d < lea_d[k] + lea_sp[k] && lea_d[k] < d + (int32_t)sz) {
                                esc = true; break;
                            }
                        }
                        if (!esc) {
                            int slot_k = -1;
                            for (int p = 0; p < npend; p++) {
                                if (p_sz[p] == 0u) continue;
                                if (p_disp[p] == d && p_sz[p] <= sz) {
                                    ops[p_idx[p]].op = IR_NOP;
                                    killed_d5 = true;
                                    p_sz[p] = sz;
                                    p_idx[p] = i;
                                    slot_k = p;
                                } else if (d < p_disp[p] + (int32_t)p_sz[p] && p_disp[p] < d + (int32_t)sz) {
                                    p_sz[p] = 0u;
                                }
                            }
                            if (slot_k < 0) {
                                int free_p = -1;
                                for (int p = 0; p < npend; p++) {
                                    if (p_sz[p] == 0u) { free_p = p; break; }
                                }
                                if (free_p < 0) {
                                    if (npend < 32) free_p = npend++;
                                    else free_p = 0;
                                }
                                p_disp[free_p] = d;
                                p_sz[free_p] = sz;
                                p_idx[free_p] = i;
                            }
                        }
                    }
                    continue;
                }
                if ((is_rbp_mem_load_or_lea(op) && (o.r2 & 15u) == RBP) ||
                    (op == IR_VLD128 && (o.r2 & 15u) == RBP) ||
                    (op == IR_VST128 && (o.r1 & 15u) == RBP)) {
                    int32_t d = (int32_t)(int64_t)o.imm;
                    int32_t sz = (op == IR_VLD128 || op == IR_VST128) ? 16 : (int32_t)rbp_mem_op_size(op);
                    if (op == IR_LEA) sz = o.aux ? (int32_t)o.aux : 1024;
                    if (sz <= 0) sz = 16;
                    for (int p = 0; p < npend; p++) {
                        if (p_sz[p] == 0u) continue;
                        if (d < p_disp[p] + (int32_t)p_sz[p] && p_disp[p] < d + sz) {
                            p_sz[p] = 0u;
                        }
                    }
                }
            }
            if (killed_d5) {
                killed_any = true;
                run_local_dce();
            }
        }

        // Pass D4: Dead 128-bit stack temp store elimination (e.g., ZSTD_wildcopy memcpy(&tmp, src, 16)
        // after v128 forwarding already removed the matching IR_VLD128!).
        // Safe whenever [RBP, d..d+15] has NO other LEA/load/store anywhere in the function!
        {
            bool killed_v128 = false;
            for (uint32_t i = 3u; i + 1u < n; i++) {
                if (ops[i].op != IR_LEA || (ops[i].r2 & 15u) != RBP) continue;
                int32_t d = (int32_t)(int64_t)ops[i].imm;
                if (d >= 0) continue;
                uint8_t ptr_r = ops[i].r1 & 15u;
                // Find the next live op using ptr_r as VST128 base (allowing 1-2 unrelated ops in between)
                uint32_t j = i + 1u;
                int32_t vst_idx = -1;
                for (uint32_t step = 0u; step < 4u && j < n; step++, j++) {
                    if (is_tgt(j)) break;
                    uint8_t jop = ops[j].op;
                    if (jop == IR_NOP) continue;
                    if (jop == IR_VST128 && (ops[j].r1 & 15u) == ptr_r && ops[j].imm == 0ULL) {
                        vst_idx = (int32_t)j;
                        break;
                    }
                    if ((op_touched_gprs(ops[j]) & (1u << ptr_r)) != 0u || is_barrier_or_cf(jop)) break;
                }
                if (vst_idx < 0) continue;
                // Check ptr_r is dead immediately after vst_idx (CFG-aware so unrolled loops like ZSTD_wildcopy work!)
                bool ptr_dead = is_reg_dead_at(ops, n, (uint32_t)vst_idx + 1u, ptr_r);
                if (!ptr_dead) continue;
                // Verify NO other instruction in the function touches [RBP, d..d+15] or escapes RBP via MOV
                bool slot_used = false;
                for (uint32_t k = 3u; k < n; k++) {
                    if (k == i || k == (uint32_t)vst_idx) continue;
                    const IrOp& ko = ops[k];
                    uint8_t kop = ko.op;
                    if (kop == IR_NOP) continue;
                    if (kop == IR_INLINE_ASM || kop == IR_RAW_BYTES ||
                        (kop == IR_MOV_RR64 && (ko.r2 & 15u) == RBP)) {
                        slot_used = true; break;
                    }
                    if (kop == IR_LEA && (ko.r2 & 15u) == RBP) {
                        int32_t kd = (int32_t)(int64_t)ko.imm;
                        if (kd < d + 16 && d < kd + 16) {
                            // Allow another write-only LEA+VST128 site to the exact same slot
                            bool other_wo = false;
                            if (kd == d) {
                                uint8_t pr2 = ko.r1 & 15u;
                                int32_t v2 = -1;
                                for (uint32_t s2 = 0u, j2 = k + 1u; s2 < 4u && j2 < n; s2++, j2++) {
                                    if (is_tgt(j2)) break;
                                    if (ops[j2].op == IR_NOP) continue;
                                    if (ops[j2].op == IR_VST128 && (ops[j2].r1 & 15u) == pr2 && ops[j2].imm == 0ULL) {
                                        v2 = (int32_t)j2; break;
                                    }
                                    if ((op_touched_gprs(ops[j2]) & (1u << pr2)) != 0u || is_barrier_or_cf(ops[j2].op)) break;
                                }
                                if (v2 >= 0) {
                                    other_wo = is_reg_dead_at(ops, n, (uint32_t)v2 + 1u, pr2);
                                }
                            }
                            if (!other_wo) { slot_used = true; break; }
                        }
                    } else if (is_rbp_mem_load_or_lea(kop) && kop != IR_LEA && (ko.r2 & 15u) == RBP) {
                        int32_t kd = (int32_t)(int64_t)ko.imm;
                        int32_t ksz = (int32_t)rbp_mem_op_size(kop);
                        if (ksz == 0) ksz = 16;
                        if (kd < d + 16 && d < kd + ksz) { slot_used = true; break; }
                    } else if (is_rbp_mem_store(kop) && (ko.r1 & 15u) == RBP) {
                        int32_t kd = (int32_t)(int64_t)ko.imm;
                        int32_t ksz = (int32_t)rbp_mem_op_size(kop);
                        if (ksz == 0) ksz = 16;
                        if (kd < d + 16 && d < kd + ksz) { slot_used = true; break; }
                    } else if ((kop == IR_VLD128 && (ko.r2 & 15u) == RBP) ||
                               (kop == IR_VST128 && (ko.r1 & 15u) == RBP)) {
                        int32_t kd = (int32_t)(int64_t)ko.imm;
                        if (kd < d + 16 && d < kd + 16) { slot_used = true; break; }
                    }
                }
                if (!slot_used) {
                    ops[i].op = IR_NOP;
                    ops[vst_idx].op = IR_NOP;
                    killed_v128 = true;
                    killed_any = true;
                }
            }
            if (killed_v128) run_local_dce();
        }

        // Pass D3: Jump-to-Jump & Constant-Boolean Jump Threading (eliminates nested UNLIKELY(a||b) chains!)
        bool threaded = false;
        auto next_live = [&](uint32_t idx) -> uint32_t {
            while (idx < n && ops[idx].op == IR_NOP) idx++;
            return idx;
        };
        for (uint32_t i = 3u; i < n; i++) {
            uint8_t op = ops[i].op;
            if (is_branch_target_op(op)) {
                uint32_t t = (uint32_t)ops[i].imm;
                uint32_t orig_t = t;
                for (int hop = 0; hop < 8 && t < n; hop++) {
                    uint32_t nl = next_live(t);
                    if (nl >= n) break;
                    t = nl;
                    if (ops[t].op == IR_JMP && (uint32_t)ops[t].imm != t) {
                        t = (uint32_t)ops[t].imm;
                    } else {
                        break;
                    }
                }
                if (t != orig_t && t < n) {
                    ops[i].imm = (uint64_t)t;
                    threaded = true;
                }
                if (op == IR_JMP && t == next_live(i + 1u)) {
                    ops[i].op = IR_NOP;
                    threaded = true;
                }
            }
        }
        // Wave 36: General backward constant-copy tracing + multi-hop switch/if jump threading
        // Traces `kr` backward across up to 32 ops in the same BB through MOV_RR64/32/MOVSXD_RR
        // (and 1-level RBP stack local copy) to a constant MOV_RI/self-XOR, then threads through
        // up to 32 consecutive CMP_RI/TEST_RR + JCC hops (all 10 integer CCs) in one shot!
        for (uint32_t j = 3u; j < n; j++) {
            if (ops[j].op != IR_JMP) continue;
            uint32_t orig_t = (uint32_t)ops[j].imm;
            uint32_t t0 = next_live(orig_t);
            if (t0 >= n) continue;
            uint32_t t1 = next_live(t0 + 1u);
            if (t1 >= n || ops[t1].op != IR_JCC) continue;
            const IrOp& to0 = ops[t0];
            uint8_t top0 = to0.op;
            uint8_t kr = 0xFFu;
            if ((top0 == IR_TEST_RR64 || top0 == IR_TEST_RR32) &&
                (to0.r1 & 15u) == (to0.r2 & 15u)) {
                kr = to0.r1 & 15u;
            } else if (top0 == IR_CMP_RI64 || top0 == IR_CMP_RI32) {
                kr = to0.r1 & 15u;
            }
            if (kr >= 16u || kr == RSP || kr == RBP) continue;

            // Backward trace for constant value of `kr` within current basic block (up to 32 ops)
            uint8_t need_reg = kr;
            bool track_stk = false;
            int32_t need_disp = 0;
            bool zext32 = false, sext32 = false;
            bool found_k = false;
            uint64_t kv = 0ULL;
            uint32_t min_k = (j > 35u) ? (j - 32u) : 3u;
            for (uint32_t k = j; k-- > min_k; ) {
                const IrOp& ko = ops[k];
                uint8_t kop = ko.op;
                if (kop == IR_NOP) { if (is_tgt(k)) break; continue; }
                if (kop == IR_JMP || kop == IR_JCC || kop == IR_CALL_SYM || kop == IR_CALL_R64 ||
                    kop == IR_RET || kop == IR_LEAVE || kop == IR_INLINE_ASM || kop == IR_RAW_BYTES ||
                    kop == IR_CLABEL || kop == IR_SW_JUMPTABLE) break;
                if (!track_stk) {
                    uint8_t r1 = ko.r1 & 15u, r2 = ko.r2 & 15u;
                    if ((kop == IR_MOV_RI64 || kop == IR_MOV_RI32) && r1 == need_reg) {
                        kv = (kop == IR_MOV_RI32) ? (uint64_t)(uint32_t)ko.imm : ko.imm;
                        if (zext32) kv = (uint64_t)(uint32_t)kv;
                        else if (sext32) kv = (uint64_t)(int64_t)(int32_t)kv;
                        found_k = true;
                        break;
                    }
                    if ((kop == IR_XOR_RR64 || kop == IR_XOR_RR32) && r1 == need_reg && r2 == need_reg) {
                        kv = 0ULL;
                        found_k = true;
                        break;
                    }
                    if (kop == IR_MOV_RR64 && r1 == need_reg) {
                        need_reg = r2;
                        if (is_tgt(k)) break;
                        continue;
                    }
                    if (kop == IR_MOV_RR32 && r1 == need_reg) {
                        need_reg = r2;
                        zext32 = true;
                        sext32 = false;
                        if (is_tgt(k)) break;
                        continue;
                    }
                    if (kop == IR_MOVSXD_RR && r1 == need_reg) {
                        need_reg = r2;
                        if (!zext32) sext32 = true;
                        if (is_tgt(k)) break;
                        continue;
                    }
                    if ((kop == IR_MOV_RM64 || kop == IR_MOV_RM32 || kop == IR_MOVSXD_RM) &&
                        r1 == need_reg && r2 == RBP && (int32_t)(int64_t)ko.imm < 0) {
                        track_stk = true;
                        need_disp = (int32_t)(int64_t)ko.imm;
                        if (kop == IR_MOV_RM32) { zext32 = true; sext32 = false; }
                        else if (kop == IR_MOVSXD_RM && !zext32) { sext32 = true; }
                        if (is_tgt(k)) break;
                        continue;
                    }
                    if ((op_written_gprs(ko) & (1u << need_reg)) != 0u) break;
                } else {
                    if (kop == IR_MOV_MR64 || kop == IR_MOV_MR32 || kop == IR_MOV_MR16 || kop == IR_MOV_MR8) {
                        if ((ko.r1 & 15u) == RBP) {
                            int32_t sd = (int32_t)(int64_t)ko.imm;
                            if (sd == need_disp && (kop == IR_MOV_MR64 || kop == IR_MOV_MR32)) {
                                if (kop == IR_MOV_MR32 && !zext32 && !sext32) break;
                                track_stk = false;
                                need_reg = ko.r2 & 15u;
                                if (is_tgt(k)) break;
                                continue;
                            }
                            if (sd > need_disp - 8 && sd < need_disp + 8) break;
                        } else {
                            break; // arbitrary pointer store may alias stack slot
                        }
                    } else if (kop == IR_VST128 || kop == IR_MOVSD_MX || kop == IR_MOVSS_MX) {
                        break;
                    }
                }
                if (is_tgt(k)) break;
            }
            if (!found_k) continue;

            // Multi-hop thread through up to 32 consecutive constant-condition branches / JMPs
            uint32_t cur_t = orig_t;
            for (int hop = 0; hop < 32; hop++) {
                uint32_t c0 = next_live(cur_t);
                if (c0 >= n) break;
                if (ops[c0].op == IR_JMP) {
                    uint32_t nt = (uint32_t)ops[c0].imm;
                    if (nt >= n || nt == cur_t) break;
                    cur_t = nt;
                    continue;
                }
                uint32_t c1 = next_live(c0 + 1u);
                if (c1 >= n || ops[c1].op != IR_JCC) break;
                const IrOp& to = ops[c0];
                uint8_t top = to.op;
                uint8_t cc = ops[c1].r1;
                bool eval_ok = false, taken = false;
                if ((top == IR_TEST_RR64 || top == IR_TEST_RR32) &&
                    (to.r1 & 15u) == kr && (to.r2 & 15u) == kr &&
                    (cc == 0x4u || cc == 0x5u)) {
                    uint64_t lv = (top == IR_TEST_RR32) ? (uint64_t)(uint32_t)kv : kv;
                    eval_ok = true;
                    taken = (cc == 0x4u) ? (lv == 0ULL) : (lv != 0ULL);
                } else if ((top == IR_CMP_RI64 || top == IR_CMP_RI32) && (to.r1 & 15u) == kr) {
                    bool is32 = (top == IR_CMP_RI32);
                    uint64_t u1 = is32 ? (uint64_t)(uint32_t)kv : kv;
                    uint64_t u2 = is32 ? (uint64_t)(uint32_t)to.imm : (uint64_t)(int64_t)(int32_t)to.imm;
                    int64_t s1 = is32 ? (int64_t)(int32_t)(uint32_t)kv : (int64_t)kv;
                    int64_t s2 = (int64_t)(int32_t)to.imm;
                    switch (cc) {
                        case 0x2u: eval_ok = true; taken = (u1 <  u2); break;
                        case 0x3u: eval_ok = true; taken = (u1 >= u2); break;
                        case 0x4u: eval_ok = true; taken = (u1 == u2); break;
                        case 0x5u: eval_ok = true; taken = (u1 != u2); break;
                        case 0x6u: eval_ok = true; taken = (u1 <= u2); break;
                        case 0x7u: eval_ok = true; taken = (u1 >  u2); break;
                        case 0xCu: eval_ok = true; taken = (s1 <  s2); break;
                        case 0xDu: eval_ok = true; taken = (s1 >= s2); break;
                        case 0xEu: eval_ok = true; taken = (s1 <= s2); break;
                        case 0xFu: eval_ok = true; taken = (s1 >  s2); break;
                        default: break;
                    }
                }
                if (!eval_ok) break;
                uint32_t nt = taken ? (uint32_t)ops[c1].imm : (c1 + 1u);
                if (nt >= n || nt == cur_t) break;
                cur_t = nt;
            }
            if (cur_t < n && cur_t != orig_t) {
                ops[j].imm = (uint64_t)cur_t;
                threaded = true;
            }
        }
        if (threaded) {
            for (uint32_t i = 0u; i < n; i++) ops[i].flags &= ~5u;
            for (uint32_t i = 0u; i < n; i++) {
                if (is_branch_target_op(ops[i].op) && ops[i].imm < n) {
                    uint32_t t = (uint32_t)ops[i].imm;
                    if ((ops[t].flags & 1u) == 0u) ops[t].flags |= 5u;
                    else ops[t].flags &= ~4u;
                }
            }
        }
        if (!dce_hit && !killed_any && !threaded) break;
    }

    // Pass F: Unreachable basic-block pruning (eliminates dead switch/if branches after constant-branch folding)
    if (n <= 8192u) {
        bool has_clabel_or_asm = false;
        for (uint32_t i = 0u; i < n; i++) {
            uint8_t op = ops[i].op;
            if (op == IR_CLABEL || op == IR_INLINE_ASM || op == IR_RAW_BYTES) {
                has_clabel_or_asm = true; break;
            }
        }
        if (!has_clabel_or_asm) {
            uint32_t reach[256];
            for (int i = 0; i < 256; i++) reach[i] = 0u;
            auto set_r = [&](uint32_t idx) -> bool {
                if (idx >= n) return false;
                uint32_t mask = 1u << (idx & 31u);
                if (reach[idx >> 5] & mask) return false;
                reach[idx >> 5] |= mask;
                return true;
            };
            auto is_r = [&](uint32_t idx) -> bool {
                return (idx < n) && ((reach[idx >> 5] & (1u << (idx & 31u))) != 0u);
            };
            set_r(0u);
            bool converged = false;
            for (int iter = 0; iter < 64; iter++) {
                bool chg = false;
                for (uint32_t i = 0u; i < n; i++) {
                    if (!is_r(i)) continue;
                    uint8_t op = ops[i].op;
                    if (op == IR_JMP) {
                        if (set_r((uint32_t)ops[i].imm)) chg = true;
                    } else if (op == IR_JCC || op == IR_SW_JT_DEFAULT) {
                        if (set_r((uint32_t)ops[i].imm)) chg = true;
                        if (set_r(i + 1u)) chg = true;
                    } else if (op == IR_SW_JT_ENTRY) {
                        if (set_r((uint32_t)ops[i].imm)) chg = true;
                        if (i + 1u < n && ops[i + 1u].op == IR_SW_JT_ENTRY && set_r(i + 1u)) chg = true;
                    } else if (op == IR_RET || op == IR_UD2) {
                        // no fallthrough
                    } else {
                        if (set_r(i + 1u)) chg = true;
                    }
                }
                if (!chg) { converged = true; break; }
            }
            bool pruned = false;
            if (converged) {
                for (uint32_t i = 3u; i < n; i++) {
                    if (!is_r(i) && ops[i].op != IR_NOP) {
                        ops[i].op = IR_NOP;
                        pruned = true;
                    }
                }
            }
            if (pruned) run_local_dce();
        }
    }

    // Pass L (Wave 12B): Store-Free Single-Entry Inner-Loop LICM (in-place, zero array growth).
    // Hoists loop-invariant header prefixes (including 1ULL << k shift idioms) and fault-safe
    // invariant loads into dead caller-saved GPRs in store-free, call-free inner loops.
    if (n <= 4096u) {
        bool can_licm = true;
        uint16_t l_bb_start[513];
        uint32_t l_nbb = 0u;
        for (uint32_t i = 3u; i < n; i++) {
            uint8_t op = ops[i].op;
            if (op == IR_CLABEL || op == IR_INLINE_ASM || op == IR_RAW_BYTES || is_sw_jt_op(op)) {
                can_licm = false; break;
            }
            bool starts = (i == 3u) || is_tgt(i);
            if (!starts && i > 3u) {
                uint8_t pop = ops[i - 1u].op;
                if (pop == IR_JMP || pop == IR_JCC || pop == IR_RET || pop == IR_UD2)
                    starts = true;
            }
            if (starts) {
                if (l_nbb >= 512u) { can_licm = false; break; }
                l_bb_start[l_nbb++] = (uint16_t)i;
            }
        }
        if (can_licm && l_nbb > 0u) {
            l_bb_start[l_nbb] = (uint16_t)n;
            auto l_find_bb = [&](uint32_t pos) -> int {
                int lo = 0, hi = (int)l_nbb - 1;
                while (lo <= hi) {
                    int mid = (lo + hi) >> 1;
                    if (l_bb_start[mid] == pos) return mid;
                    if (l_bb_start[mid] < pos) lo = mid + 1;
                    else hi = mid - 1;
                }
                return -1;
            };
            static constexpr uint16_t L_CALL_ARG =
                (uint16_t)((1u << RAX) | (1u << RCX) | (1u << RDX) | (1u << RSI) |
                           (1u << RDI) | (1u << R8)  | (1u << R9)  | (1u << RSP) | (1u << RBP));
            static constexpr uint16_t L_CALL_CLOB =
                (uint16_t)((1u << RAX) | (1u << RCX) | (1u << RDX) | (1u << RSI) |
                           (1u << RDI) | (1u << R8)  | (1u << R9)  | (1u << R10) | (1u << R11));
            uint16_t l_use[512], l_def[512], l_in[512], l_out[512];
            int16_t  l_s0[512], l_s1[512];
            uint8_t  l_term[512];
            for (uint32_t b = 0u; b < l_nbb; b++) {
                uint32_t s = l_bb_start[b], e = l_bb_start[b + 1u];
                uint16_t u = 0u, d = 0u;
                uint8_t last_op = IR_NOP;
                uint32_t last_imm = 0u;
                for (uint32_t i = s; i < e; i++) {
                    const IrOp& o = ops[i];
                    uint8_t op = o.op;
                    if (op == IR_NOP) continue;
                    last_op = op; last_imm = (uint32_t)o.imm;
                    uint16_t rg = 0u, wg = 0u;
                    if (op == IR_RET || op == IR_LEAVE) { rg = leave_live; wg = 0xFFFFu; }
                    else if (op == IR_CALL_SYM) { rg = L_CALL_ARG; wg = L_CALL_CLOB; }
                    else if (op == IR_CALL_R64) { rg = (uint16_t)(L_CALL_ARG | (1u << (o.r1 & 15u))); wg = L_CALL_CLOB; }
                    else if (op == IR_JMP || op == IR_JCC || op == IR_UD2) { rg = 0u; wg = 0u; }
                    else if (op == IR_SETCC) { rg = 0u; wg = (uint16_t)(1u << (o.r2 & 15u)); }
                    else if (op == IR_ASM_BARRIER || op == IR_REP_MOVSB || op == IR_REP_STOSB || (o.flags & 0x30u) != 0u) { rg = 0xFFFFu; wg = 0u; }
                    else { rg = op_read_gprs_exact(o); wg = op_written_gprs(o); }
                    u |= (uint16_t)(rg & ~d);
                    d |= wg;
                }
                l_use[b] = u; l_def[b] = d; l_in[b] = u; l_out[b] = 0u;
                l_s0[b] = -1; l_s1[b] = -1; l_term[b] = 0u;
                if (last_op == IR_RET) l_term[b] = 1u;
                else if (last_op == IR_UD2) l_term[b] = 2u;
                else if (last_op == IR_JMP) {
                    int tb = l_find_bb(last_imm);
                    if (tb >= 0) l_s0[b] = (int16_t)tb; else l_term[b] = 1u;
                } else if (last_op == IR_JCC) {
                    int tb = l_find_bb(last_imm);
                    l_s0[b] = (tb >= 0) ? (int16_t)tb : -2;
                    l_s1[b] = (b + 1u < l_nbb) ? (int16_t)(b + 1u) : -2;
                } else {
                    l_s0[b] = (b + 1u < l_nbb) ? (int16_t)(b + 1u) : -2;
                }
            }
            for (int iter = 0; iter < 24; iter++) {
                bool chg = false;
                for (int b = (int)l_nbb - 1; b >= 0; b--) {
                    uint16_t ov = 0u;
                    if (l_term[b] == 1u) ov = leave_live;
                    else if (l_term[b] == 2u) ov = 0u;
                    else {
                        if (l_s0[b] >= 0) ov |= l_in[l_s0[b]]; else if (l_s0[b] == -2) ov |= 0xFFFFu;
                        if (l_s1[b] >= 0) ov |= l_in[l_s1[b]]; else if (l_s1[b] == -2) ov |= 0xFFFFu;
                    }
                    uint16_t iv = (uint16_t)(l_use[b] | (ov & ~l_def[b]));
                    if (iv != l_in[b] || ov != l_out[b]) { l_in[b] = iv; l_out[b] = ov; chg = true; }
                }
                if (!chg) break;
            }

            auto is_comm_alu_rr = [](uint8_t op) -> bool {
                return op == IR_IMUL_RR64 || op == IR_IMUL_RR32 ||
                       op == IR_ADD_RR64  || op == IR_ADD_RR32  ||
                       op == IR_AND_RR64  || op == IR_AND_RR32  ||
                       op == IR_OR_RR64   || op == IR_OR_RR32   ||
                       op == IR_XOR_RR64  || op == IR_XOR_RR32;
            };
            auto can_rewrite_pure_read = [](const IrOp& o, uint8_t old_r) -> bool {
                uint8_t op = o.op;
                if (op == IR_MOV_RR64 || op == IR_MOV_RR32 || op == IR_LEA ||
                    op == IR_MOVZX_RR8 || op == IR_MOVSX_RR8 ||
                    op == IR_MOVZX_RR16 || op == IR_MOVSX_RR16 || op == IR_MOVSXD_RR ||
                    op == IR_MOV_RM64 || op == IR_MOV_RM32 || op == IR_MOVSXD_RM ||
                    op == IR_MOVZX_RM8 || op == IR_MOVSX_RM8 ||
                    op == IR_MOVZX_RM16 || op == IR_MOVSX_RM16 ||
                    op == IR_IMUL_RRI64) {
                    return (o.r2 & 15u) == old_r;
                }
                if (op == IR_ADD_RR64 || op == IR_SUB_RR64 || op == IR_AND_RR64 || op == IR_OR_RR64 || op == IR_XOR_RR64 ||
                    op == IR_ADD_RR32 || op == IR_SUB_RR32 || op == IR_AND_RR32 || op == IR_OR_RR32 || op == IR_XOR_RR32 ||
                    op == IR_IMUL_RR64 || op == IR_IMUL_RR32) {
                    return ((o.r1 & 15u) != old_r) && ((o.r2 & 15u) == old_r);
                }
                if (op == IR_CMP_RR64 || op == IR_CMP_RR32 || op == IR_TEST_RR64 || op == IR_TEST_RR32) {
                    return ((o.r1 & 15u) == old_r) || ((o.r2 & 15u) == old_r);
                }
                if (op == IR_CMP_RI64 || op == IR_CMP_RI32) {
                    return (o.r1 & 15u) == old_r;
                }
                return false;
            };
            auto do_rewrite_pure_read = [](IrOp& o, uint8_t old_r, uint8_t new_r) {
                uint8_t op = o.op;
                if (op == IR_CMP_RR64 || op == IR_CMP_RR32 || op == IR_TEST_RR64 || op == IR_TEST_RR32) {
                    if ((o.r1 & 15u) == old_r) o.r1 = new_r;
                    if ((o.r2 & 15u) == old_r) o.r2 = new_r;
                } else if (op == IR_CMP_RI64 || op == IR_CMP_RI32) {
                    if ((o.r1 & 15u) == old_r) o.r1 = new_r;
                } else {
                    if ((o.r2 & 15u) == old_r) o.r2 = new_r;
                }
            };
            auto is_inv_load_op = [](uint8_t op) -> bool {
                return op == IR_MOV_RM64 || op == IR_MOV_RM32 || op == IR_MOVSXD_RM ||
                       op == IR_MOVZX_RM8 || op == IR_MOVSX_RM8 ||
                       op == IR_MOVZX_RM16 || op == IR_MOVSX_RM16;
            };

            bool hoisted_any = false;
            static constexpr uint8_t FREE_PREF[9] = { R10, R11, RDI, RSI, R8, R9, RDX, RCX, RAX };

            for (uint32_t B = 5u; B < n; B++) {
                if (ops[B].op != IR_JMP) continue;
                uint32_t H = (uint32_t)ops[B].imm;
                if (H < 4u || H >= B || (B - H) > 128u) continue;
                int hb = l_find_bb(H);
                if (hb < 0) continue;
                if (ops[H].op == IR_JCC || ops[H].op == IR_SETCC) continue;

                // Verify single-entry (no external branch into (H..B]) and store-free, call-free, inner-loop-free
                bool loop_ok = true;
                bool has_ext_jump_to_H = false;
                for (uint32_t k = 3u; k < n && loop_ok; k++) {
                    if (k >= H && k <= B) continue;
                    if (is_branch_target_op(ops[k].op)) {
                        uint32_t bt = (uint32_t)ops[k].imm;
                        if (bt > H && bt <= B) loop_ok = false;
                        else if (bt == H) has_ext_jump_to_H = true;
                    }
                }
                if (!loop_ok) continue;

                uint16_t loop_wr = 0u, loop_touch = 0u;
                for (uint32_t k = H; k < B; k++) {
                    const IrOp& ko = ops[k];
                    uint8_t kop = ko.op;
                    if (kop == IR_NOP) continue;
                    if (is_rbp_mem_store(kop) || kop == IR_VST128 ||
                        kop == IR_CALL_SYM || kop == IR_CALL_R64 ||
                        kop == IR_PUSH || kop == IR_POP || kop == IR_RET || kop == IR_LEAVE ||
                        kop == IR_UD2 || kop == IR_REP_MOVSB || kop == IR_REP_STOSB ||
                        kop == IR_ASM_BARRIER || (ko.flags & 0x30u) != 0u) {
                        loop_ok = false; break;
                    }
                    if (kop == IR_JMP || kop == IR_JCC) {
                        uint32_t bt = (uint32_t)ko.imm;
                        if (bt <= k && bt != H) { loop_ok = false; break; } // nested backedge
                        continue;
                    }
                    loop_wr |= op_written_gprs(ko);
                    loop_touch |= (uint16_t)(op_read_gprs_exact(ko) | op_written_gprs(ko));
                }
                if (!loop_ok) continue;

                uint16_t live_H = l_in[hb];
                uint16_t free_pool = 0u;
                for (int fi = 0; fi < 9; fi++) {
                    uint8_t r = FREE_PREF[fi];
                    if (((live_H | loop_touch) & (1u << r)) == 0u) free_pool |= (uint16_t)(1u << r);
                }
                if (free_pool == 0u) continue;

                auto alloc_free = [&]() -> uint8_t {
                    for (int fi = 0; fi < 9; fi++) {
                        uint8_t r = FREE_PREF[fi];
                        if (free_pool & (1u << r)) {
                            free_pool &= (uint16_t)~(1u << r);
                            return r;
                        }
                    }
                    return 0xFFu;
                };

                // Collect preheader fault-safe [base, disp] pairs using forward value-group tracking
                // (handles `mov x22, x20; ldr [x20, #off]; mov x20, #0` where x22 keeps x20's original group!).
                uint8_t ph_grp[16];
                int32_t ph_disp[16];
                int n_ph = 0;
                uint8_t cur_grp[16];
                {
                    uint8_t next_gid = 16u;
                    auto reset_ph = [&]() {
                        for (int r = 0; r < 16; r++) cur_grp[r] = (uint8_t)r;
                        next_gid = 16u;
                        n_ph = 0;
                    };
                    reset_ph();
                    uint32_t start_ph = (H > 32u) ? (H - 32u) : 3u;
                    for (uint32_t p = start_ph; p < H; p++) {
                        if (p > start_ph && is_tgt(p)) reset_ph();
                        const IrOp& po = ops[p];
                        uint8_t pop = po.op;
                        if (pop == IR_NOP) continue;
                        if (is_barrier_or_cf(pop) || pop == IR_CALL_SYM || pop == IR_CALL_R64 ||
                            pop == IR_JMP || pop == IR_JCC) {
                            reset_ph();
                            continue;
                        }
                        if (is_inv_load_op(pop)) {
                            uint8_t lb = po.r2 & 15u;
                            int32_t ld = (int32_t)(int64_t)po.imm;
                            if (lb != RSP && lb != RBP && n_ph < 16) {
                                ph_grp[n_ph] = cur_grp[lb];
                                ph_disp[n_ph] = ld;
                                n_ph++;
                            }
                        }
                        if (pop == IR_MOV_RR64) {
                            uint8_t dr = po.r1 & 15u, sr = po.r2 & 15u;
                            cur_grp[dr] = cur_grp[sr];
                            continue;
                        }
                        uint16_t wg = op_written_gprs(po);
                        for (int r = 0; r < 16; r++) {
                            if (wg & (1u << r)) cur_grp[r] = next_gid++;
                        }
                    }
                }
                auto is_ph_safe = [&](uint8_t base, int32_t disp) -> bool {
                    uint8_t bg = cur_grp[base & 15u];
                    for (int m = 0; m < n_ph; m++) {
                        if (ph_grp[m] == bg && ph_disp[m] == disp) return true;
                    }
                    return false;
                };

                // Helper: redirect internal branches in [H_new..B] after rotating ops[H..k] right by 1
                auto fix_internal_rotate = [&](uint32_t old_H, uint32_t k_idx) {
                    for (uint32_t m = old_H + 1u; m <= B; m++) {
                        if (ops[m].op == IR_JMP || ops[m].op == IR_JCC) {
                            uint32_t bt = (uint32_t)ops[m].imm;
                            if (bt == old_H) ops[m].imm = (uint64_t)(old_H + 1u);
                            else if (bt > old_H && bt <= k_idx) ops[m].imm = (uint64_t)(bt + 1u);
                        }
                    }
                };
                auto fix_internal_advance = [&](uint32_t old_H, uint32_t new_H) {
                    for (uint32_t m = new_H; m <= B; m++) {
                        if (ops[m].op == IR_JMP || ops[m].op == IR_JCC) {
                            if ((uint32_t)ops[m].imm == old_H) ops[m].imm = (uint64_t)new_H;
                        }
                    }
                };

                // Pass L1: Hoist invariant header prefix (including 1ULL << k shift pairs!)
                for (int step = 0; step < 6 && H + 1u < B; step++) {
                    if (ops[H].op == IR_NOP) {
                        uint32_t old_H = H; H++;
                        fix_internal_advance(old_H, H);
                        continue;
                    }
                    // Check 2-op shift pair at H, H+1: MOV_RR64/32 RCX, src; SHL/SHR/SAR_CL dst
                    if (H + 2u < B && !is_tgt(H + 1u) &&
                        (ops[H].op == IR_MOV_RR64 || ops[H].op == IR_MOV_RR32) &&
                        (ops[H].r1 & 15u) == RCX) {
                        uint8_t sh_src = ops[H].r2 & 15u;
                        uint8_t op1 = ops[H + 1u].op;
                        bool is_sh_cl = (op1 == IR_SHL_CL64 || op1 == IR_SHL_CL32 ||
                                         op1 == IR_SHR_CL64 || op1 == IR_SHR_CL32 ||
                                         op1 == IR_SAR_CL64 || op1 == IR_SAR_CL32);
                        uint8_t sh_dst = ops[H + 1u].r1 & 15u;
                        if (is_sh_cl && (loop_wr & (1u << sh_src)) == 0u &&
                            (loop_wr & (1u << sh_dst)) == 0u &&
                            sh_dst != RSP && sh_dst != RBP && sh_dst != RCX) {
                            // Ensure RCX is dead right after H+1 (overwritten before read in [H+2..B] and not live at H)
                            bool rcx_overwritten = false;
                            bool rcx_read = false;
                            for (uint32_t j = H + 2u; j < B; j++) {
                                if (ops[j].op == IR_NOP) continue;
                                if (is_tgt(j) || ops[j].op == IR_JMP || ops[j].op == IR_JCC) break;
                                if (op_read_gprs_exact(ops[j]) & (1u << RCX)) { rcx_read = true; break; }
                                if (op_written_gprs(ops[j]) & (1u << RCX)) { rcx_overwritten = true; break; }
                            }
                            bool fl_used = (ops[H + 2u].op == IR_JCC || ops[H + 2u].op == IR_SETCC);
                            if (!rcx_read && (rcx_overwritten || (live_H & (1u << RCX)) == 0u) && !fl_used) {
                                uint32_t old_H = H;
                                H += 2u;
                                fix_internal_advance(old_H, H);
                                hoisted_any = true;
                                continue;
                            }
                        }
                    }

                    // Single invariant op at H
                    const IrOp& ho = ops[H];
                    uint8_t hop = ho.op;
                    bool is_inv_single = false;
                    if (is_inv_load_op(hop)) {
                        uint8_t lb = ho.r2 & 15u;
                        // At header H (before any branch in loop!), any invariant base is fault-safe!
                        if ((loop_wr & (1u << lb)) == 0u && lb != RSP) is_inv_single = true;
                    } else if (hop == IR_MOV_RI64 || hop == IR_MOV_RI32 || hop == IR_LEA_RIP_RELOC) {
                        is_inv_single = true;
                    } else if (hop == IR_LEA || hop == IR_MOV_RR64 || hop == IR_MOV_RR32 ||
                               hop == IR_MOVZX_RR8 || hop == IR_MOVSX_RR8 ||
                               hop == IR_MOVZX_RR16 || hop == IR_MOVSX_RR16 || hop == IR_MOVSXD_RR) {
                        uint8_t sr = ho.r2 & 15u;
                        if ((loop_wr & (1u << sr)) == 0u) is_inv_single = true;
                    }
                    if (!is_inv_single) break;
                    uint8_t dst = ho.r1 & 15u;
                    if (dst == RSP || dst == RBP) break;
                    if (ops[H + 1u].op == IR_JCC || ops[H + 1u].op == IR_SETCC) break;

                    // Verify all reads of dst before dst is overwritten in the header block can be rewritten
                    uint32_t use_end = H + 1u;
                    bool rewrite_ok = true;
                    bool dst_killed = false;
                    bool has_use = false;
                    for (uint32_t j = H + 1u; j < B; j++) {
                        if (is_tgt(j)) { rewrite_ok = false; break; }
                        uint8_t jop = ops[j].op;
                        if (jop == IR_NOP) continue;
                        if (jop == IR_JMP || jop == IR_JCC) {
                            // Allowed if dst is dead at exit of header block hb!
                            if ((l_out[hb] & (1u << dst)) == 0u) {
                                dst_killed = true;
                                use_end = j;
                            } else {
                                rewrite_ok = false;
                            }
                            break;
                        }
                        uint16_t rg = op_read_gprs_exact(ops[j]);
                        uint16_t wg = op_written_gprs(ops[j]);
                        if (rg & (1u << dst)) {
                            // Allow SHL_CL/SHR_CL/SAR_CL on dst ONLY if dst is being hoisted to r_free and SHL_CL is next!
                            bool sh_self = (jop == IR_SHL_CL64 || jop == IR_SHL_CL32 ||
                                            jop == IR_SHR_CL64 || jop == IR_SHR_CL32 ||
                                            jop == IR_SAR_CL64 || jop == IR_SAR_CL32) &&
                                           ((ops[j].r1 & 15u) == dst) && (dst != RCX);
                            if (!can_rewrite_pure_read(ops[j], dst) && !sh_self) {
                                rewrite_ok = false; break;
                            }
                            has_use = true;
                        }
                        if (wg & (1u << dst)) {
                            // If sh_self, dst continues holding the shifted value until next overwrite!
                            bool sh_self = (jop == IR_SHL_CL64 || jop == IR_SHL_CL32 ||
                                            jop == IR_SHR_CL64 || jop == IR_SHR_CL32 ||
                                            jop == IR_SAR_CL64 || jop == IR_SAR_CL32) &&
                                           ((ops[j].r1 & 15u) == dst);
                            if (!sh_self) { dst_killed = true; use_end = j + 1u; break; }
                        }
                        use_end = j + 1u;
                    }
                    if (!rewrite_ok || !dst_killed || !has_use) break;
                    uint8_t rf = alloc_free();
                    if (rf == 0xFFu) break;
                    ops[H].r1 = rf;
                    for (uint32_t j = H + 1u; j < use_end; j++) {
                        uint8_t jop = ops[j].op;
                        if (jop == IR_NOP) continue;
                        if ((jop == IR_SHL_CL64 || jop == IR_SHL_CL32 ||
                             jop == IR_SHR_CL64 || jop == IR_SHR_CL32 ||
                             jop == IR_SAR_CL64 || jop == IR_SAR_CL32) && ((ops[j].r1 & 15u) == dst)) {
                            ops[j].r1 = rf;
                        } else if (op_read_gprs_exact(ops[j]) & (1u << dst)) {
                            do_rewrite_pure_read(ops[j], dst, rf);
                        }
                    }
                    uint32_t old_H = H;
                    H++;
                    fix_internal_advance(old_H, H);
                    hoisted_any = true;
                }

                // Pass L2: Hoist fault-safe invariant loads from anywhere inside [H..B-1]
                bool seen_br = false;
                for (uint32_t k = H; k < B && free_pool != 0u; k++) {
                    uint8_t kop = ops[k].op;
                    if (kop == IR_NOP) continue;
                    if (kop == IR_JMP || kop == IR_JCC) { seen_br = true; continue; }
                    if (!is_inv_load_op(kop)) continue;
                    if (k > H && is_tgt(k)) continue;
                    uint8_t lb = ops[k].r2 & 15u;
                    uint8_t dst = ops[k].r1 & 15u;
                    int32_t ld = (int32_t)(int64_t)ops[k].imm;
                    if (dst == RSP || dst == RBP || lb == RSP) continue;
                    if ((loop_wr & (1u << lb)) != 0u) continue;
                    bool fault_safe = (lb == RBP && ld < 0) || !seen_br || is_ph_safe(lb, ld);
                    if (!fault_safe) continue;

                    // Case A: pure-read consumers in same BB before dst is overwritten
                    bool case_a_ok = true;
                    bool dst_killed = false;
                    bool has_use = false;
                    uint32_t use_end = k + 1u;
                    for (uint32_t j = k + 1u; j < B; j++) {
                        if (is_tgt(j)) { case_a_ok = false; break; }
                        uint8_t jop = ops[j].op;
                        if (jop == IR_NOP) continue;
                        if (jop == IR_JMP || jop == IR_JCC) { case_a_ok = false; break; }
                        uint16_t rg = op_read_gprs_exact(ops[j]);
                        uint16_t wg = op_written_gprs(ops[j]);
                        if (rg & (1u << dst)) {
                            if (!can_rewrite_pure_read(ops[j], dst)) { case_a_ok = false; break; }
                            has_use = true;
                        }
                        if (wg & (1u << dst)) { dst_killed = true; use_end = j + 1u; break; }
                        use_end = j + 1u;
                    }
                    if (case_a_ok && dst_killed && has_use) {
                        uint8_t rf = alloc_free();
                        if (rf == 0xFFu) break;
                        for (uint32_t j = k + 1u; j < use_end; j++) {
                            if (ops[j].op != IR_NOP && (op_read_gprs_exact(ops[j]) & (1u << dst)))
                                do_rewrite_pure_read(ops[j], dst, rf);
                        }
                        IrOp hoisted = ops[k];
                        hoisted.r1 = rf;
                        hoisted.flags = 0u;
                        for (uint32_t m = k; m > H; m--) ops[m] = ops[m - 1u];
                        ops[H] = hoisted;
                        uint32_t old_H = H;
                        H++;
                        fix_internal_rotate(old_H, k);
                        hoisted_any = true;
                        continue;
                    }

                    // Case B / C: ops[k+1] is commutative ALU_RR dst, r2 (e.g. IMUL_RR64 RAX, RCX)
                    uint32_t k1 = k + 1u;
                    while (k1 < B && ops[k1].op == IR_NOP && !is_tgt(k1)) k1++;
                    if (k1 < B && !is_tgt(k1) && is_comm_alu_rr(ops[k1].op) && (ops[k1].r1 & 15u) == dst) {
                        uint8_t r2 = ops[k1].r2 & 15u;
                        uint32_t k2 = k1 + 1u;
                        while (k2 < B && ops[k2].op == IR_NOP && !is_tgt(k2)) k2++;
                        // Case B: k2 is MOV_RR64 out, dst, and dst is overwritten before read after k2
                        if (k2 < B && !is_tgt(k2) &&
                            (ops[k2].op == IR_MOV_RR64 || ops[k2].op == IR_MOV_RR32) &&
                            (ops[k2].r2 & 15u) == dst) {
                            uint8_t out_r = ops[k2].r1 & 15u;
                            if (out_r != dst && out_r != r2 && out_r != RSP && out_r != RBP) {
                                bool dst_dead_after = false;
                                for (uint32_t j = k2 + 1u; j < B; j++) {
                                    if (is_tgt(j) || ops[j].op == IR_JMP || ops[j].op == IR_JCC) break;
                                    if (ops[j].op == IR_NOP) continue;
                                    if (op_read_gprs_exact(ops[j]) & (1u << dst)) break;
                                    if (op_written_gprs(ops[j]) & (1u << dst)) { dst_dead_after = true; break; }
                                }
                                bool fl_used = (k2 + 1u < B && (ops[k2 + 1u].op == IR_JCC || ops[k2 + 1u].op == IR_SETCC));
                                if (dst_dead_after && !fl_used) {
                                    uint8_t rf = alloc_free();
                                    if (rf == 0xFFu) break;
                                    IrOp alu_op = ops[k1];
                                    alu_op.r1 = out_r;
                                    alu_op.r2 = r2;
                                    ops[k1].op = (ops[k2].op == IR_MOV_RR32) ? IR_MOV_RR32 : IR_MOV_RR64;
                                    ops[k1].r1 = out_r;
                                    ops[k1].r2 = rf;
                                    ops[k1].imm = 0ULL;
                                    ops[k2] = alu_op;
                                    IrOp hoisted = ops[k];
                                    hoisted.r1 = rf;
                                    hoisted.flags = 0u;
                                    for (uint32_t m = k; m > H; m--) ops[m] = ops[m - 1u];
                                    ops[H] = hoisted;
                                    uint32_t old_H = H;
                                    H++;
                                    fix_internal_rotate(old_H, k);
                                    hoisted_any = true;
                                    continue;
                                }
                            }
                        }
                        // Case C: k2 is a single pure-read consumer of dst, dst is dead after k2,
                        // and r2 is NOT read by k2 and overwritten before read after k1!
                        if (k2 < B && !is_tgt(k2) && r2 != dst && r2 != RSP && r2 != RBP &&
                            can_rewrite_pure_read(ops[k2], dst) &&
                            (op_read_gprs_exact(ops[k2]) & (1u << r2)) == 0u) {
                            bool dst_dead_after = ((op_written_gprs(ops[k2]) & (1u << dst)) != 0u);
                            bool r2_dead_after  = ((op_written_gprs(ops[k2]) & (1u << r2)) != 0u);
                            // Find the BB containing k2 so we can check l_out[kb] at IR_JMP/IR_JCC
                            int kb = -1;
                            for (int bi = (int)l_nbb - 1; bi >= 0; bi--) {
                                if (l_bb_start[bi] <= k2) { kb = bi; break; }
                            }
                            for (uint32_t j = k2 + 1u; j < B && (!dst_dead_after || !r2_dead_after); j++) {
                                if (is_tgt(j)) break;
                                if (ops[j].op == IR_JMP || ops[j].op == IR_JCC) {
                                    if (kb >= 0) {
                                        if (!dst_dead_after && (l_out[kb] & (1u << dst)) == 0u) dst_dead_after = true;
                                        if (!r2_dead_after  && (l_out[kb] & (1u << r2))  == 0u) r2_dead_after  = true;
                                    }
                                    break;
                                }
                                if (ops[j].op == IR_NOP) continue;
                                uint16_t rg = op_read_gprs_exact(ops[j]);
                                uint16_t wg = op_written_gprs(ops[j]);
                                if (!dst_dead_after) {
                                    if (rg & (1u << dst)) break;
                                    if (wg & (1u << dst)) dst_dead_after = true;
                                }
                                if (!r2_dead_after) {
                                    if (rg & (1u << r2)) break;
                                    if (wg & (1u << r2)) r2_dead_after = true;
                                }
                            }
                            if (dst_dead_after && r2_dead_after) {
                                uint8_t rf = alloc_free();
                                if (rf == 0xFFu) break;
                                ops[k1].r1 = r2;
                                ops[k1].r2 = rf;
                                do_rewrite_pure_read(ops[k2], dst, r2);
                                IrOp hoisted = ops[k];
                                hoisted.r1 = rf;
                                hoisted.flags = 0u;
                                for (uint32_t m = k; m > H; m--) ops[m] = ops[m - 1u];
                                ops[H] = hoisted;
                                uint32_t old_H = H;
                                H++;
                                fix_internal_rotate(old_H, k);
                                hoisted_any = true;
                                continue;
                            }
                        }
                    }

                    // Case D (Wave 13B): Preheader IR_NOP slot hoist-with-MOV!
                    // Places the invariant load into a free IR_NOP right before H and replaces ops[k]
                    // with a 0-cycle register MOV (which AArch64 try_emit_3addr_arm64 fuses directly into
                    // the following RMW op like `mul x9, x12, x3`!).
                    if (!has_ext_jump_to_H && H > 3u && ops[H - 1u].op == IR_NOP && !is_tgt(H - 1u) &&
                        (kop == IR_MOV_RM64 || kop == IR_MOV_RM32 || kop == IR_MOVSXD_RM ||
                         kop == IR_MOVZX_RM8 || kop == IR_MOVZX_RM16)) {
                        uint8_t rf = alloc_free();
                        if (rf == 0xFFu) break;
                        IrOp hoisted = ops[k];
                        hoisted.r1 = rf;
                        hoisted.flags = 0u;
                        ops[H - 1u] = hoisted;
                        ops[k].op = (kop == IR_MOV_RM64 || kop == IR_MOVSXD_RM) ? IR_MOV_RR64 : IR_MOV_RR32;
                        ops[k].r1 = dst;
                        ops[k].r2 = rf;
                        ops[k].imm = 0ULL;
                        hoisted_any = true;
                        continue;
                    }
                }
            }
            if (hoisted_any) {
                for (uint32_t i = 0u; i < n; i++) ops[i].flags &= ~5u;
                for (uint32_t i = 0u; i < n; i++) {
                    if (is_branch_target_op(ops[i].op) && ops[i].imm < n) {
                        uint32_t t = (uint32_t)ops[i].imm;
                        if ((ops[t].flags & 1u) == 0u) ops[t].flags |= 5u;
                        else ops[t].flags &= ~4u;
                    }
                }
                run_local_dce();
            }
        }
    }

    // Pass D1b: Wave 18 Hardware Shift-Count Mask Elision + Backward Copy-Coalescing.
    // 1) Eliminates redundant `& 63` (64-bit) / `& 31` (32-bit) masks on RCX right before
    //    variable shifts (both x86-64 and AArch64 hardware mask shift counts modulo width).
    // 2) Eliminates redundant temp-register copies (`pure_def src; ...; mov dst, src` -> `pure_def dst`),
    //    especially ABI argument setup before calls and post-schedule register relays.
    {
        auto is_callee_saved_gpr = [](uint8_t r) -> bool {
            return r == RBX || r == R12 || r == R13 || r == R14 || r == R15;
        };
        // Wave 32: Iterative 8-slot worklist deadness (up to 6 nested JCC splits & 128 steps)
        auto is_src_dead_after = [&](uint32_t start_idx, uint8_t reg) -> bool {
            uint32_t wl[8];
            int wn = 1;
            int splits = 0;
            wl[0] = start_idx;
            bool cs = is_callee_saved_gpr(reg);
            while (wn > 0) {
                uint32_t cur = wl[--wn];
                bool path_dead = false;
                int steps = 0;
                while (steps < 128 && cur < n) {
                    const IrOp& o = ops[cur];
                    uint8_t op = o.op;
                    if (op == IR_NOP) { cur++; continue; }
                    steps++;
                    if (op == IR_JMP) {
                        if (o.imm < n) { cur = (uint32_t)o.imm; continue; }
                        return false;
                    }
                    if (op == IR_JCC) {
                        uint32_t tgt = (uint32_t)o.imm;
                        if (tgt >= n || splits >= 6 || wn + 2 > 8) return false;
                        wl[wn++] = cur + 1u;
                        wl[wn++] = tgt;
                        splits++;
                        path_dead = true;
                        break;
                    }
                    if (op == IR_CALL_SYM) {
                        if (reg == R10 || reg == R11) { path_dead = true; break; }
                        if (cs) { cur++; continue; }
                        return false;
                    }
                    if (op == IR_CALL_R64) {
                        if ((o.r1 & 15u) == reg) return false;
                        if (reg == R10 || reg == R11) { path_dead = true; break; }
                        if (cs) { cur++; continue; }
                        return false;
                    }
                    if (op == IR_RET || op == IR_LEAVE) {
                        if (reg != RAX && reg != RDX && reg != RBP && reg != RSP && !cs) {
                            path_dead = true; break;
                        }
                        return false;
                    }
                    if (op == IR_MOV_RI64 || op == IR_MOV_RI32 || op == IR_LEA_RIP_RELOC ||
                        op == IR_MOV_RIP_GOT || op == IR_MOV_SYM_32S) {
                        if ((o.r1 & 15u) == reg) { path_dead = true; break; }
                    } else if (op == IR_SETCC) {
                        if ((o.r2 & 15u) == reg) { path_dead = true; break; }
                    } else if (op == IR_MOV_RR64 || op == IR_MOV_RR32 || op == IR_MOVSXD_RR ||
                               op == IR_MOVSX_RR8 || op == IR_MOVZX_RR8 || op == IR_MOVSX_RR16 || op == IR_MOVZX_RR16 ||
                               op == IR_MOV_RM64 || op == IR_MOV_RM32 || op == IR_MOVSXD_RM ||
                               op == IR_MOVSX_RM8 || op == IR_MOVZX_RM8 || op == IR_MOVSX_RM16 || op == IR_MOVZX_RM16 ||
                               op == IR_LEA) {
                        if ((o.r2 & 15u) == reg) return false;
                        if ((o.r1 & 15u) == reg) { path_dead = true; break; }
                    } else {
                        if (op_touched_gprs(o) & (1u << reg)) return false;
                    }
                    if (is_barrier_or_cf(op)) return false;
                    cur++;
                }
                if (!path_dead) return false;
            }
            return true;
        };

        // Refresh branch-target flags so backward scan never crosses a join point
        for (uint32_t i = 0u; i < n; i++) ops[i].flags &= ~1u;
        for (uint32_t i = 0u; i < n; i++) {
            if (is_branch_target_op(ops[i].op) && ops[i].imm < n) {
                ops[(uint32_t)ops[i].imm].flags |= 1u;
            }
        }

        // 1) Hardware shift-count mask elision (& 63 for 64-bit shifts, & 31 for 32-bit shifts)
        // Wave 20/31: Scans backward across independent ops, JCC exits, callee-saved calls,
        // `MOV_RR sh_reg, src` relays, and loop-invariant headers into preheaders.
        bool shift_elided = false;
        auto can_cross_loop_header = [&](int hdr, uint8_t reg) -> bool {
            if (hdr <= 3) return false;
            int prev = hdr - 1;
            while (prev >= 3 && ops[prev].op == IR_NOP) prev--;
            if (prev < 3) return false;
            uint8_t pop = ops[prev].op;
            if (pop == IR_JMP || pop == IR_RET || pop == IR_LEAVE || pop == IR_UD2 ||
                pop == IR_SW_JT_ENTRY) return false;
            uint32_t max_back = 0u;
            for (uint32_t m = 0u; m < n; m++) {
                if (is_branch_target_op(ops[m].op) && (uint32_t)ops[m].imm == (uint32_t)hdr) {
                    if ((int)m <= hdr) return false;
                    if (m > max_back) max_back = m;
                }
            }
            if (max_back == 0u || max_back - (uint32_t)hdr > 512u) return false;
            bool cs = is_callee_saved_gpr(reg);
            for (uint32_t m = (uint32_t)hdr; m <= max_back; m++) {
                uint8_t mop = ops[m].op;
                if (mop == IR_NOP) continue;
                if (mop == IR_INLINE_ASM || mop == IR_RAW_BYTES) return false;
                if ((mop == IR_CALL_SYM || mop == IR_CALL_R64) && !cs) return false;
                if (op_written_gprs(ops[m]) & (1u << reg)) return false;
            }
            return true;
        };
        auto find_const_before = [&](int from, uint8_t reg, uint64_t& out_c) -> bool {
            int steps = 0;
            int hdr_cross = 0;
            for (int k = from; k >= 3 && steps < 128; k--) {
                uint8_t kop = ops[k].op;
                if (kop == IR_NOP) continue;
                steps++;
                if (kop == IR_JCC) {
                    if ((ops[k].flags & 1u) != 0u) {
                        if (hdr_cross >= 2 || !can_cross_loop_header(k, reg)) return false;
                        hdr_cross++;
                    }
                    continue;
                }
                if (kop == IR_CALL_SYM || kop == IR_CALL_R64) {
                    if (!is_callee_saved_gpr(reg)) return false;
                    if ((ops[k].flags & 1u) != 0u) {
                        if (hdr_cross >= 2 || !can_cross_loop_header(k, reg)) return false;
                        hdr_cross++;
                    }
                    continue;
                }
                if (is_barrier_or_cf(kop)) return false;
                if ((kop == IR_MOV_RI32 || kop == IR_MOV_RI64) && (ops[k].r1 & 15u) == reg) {
                    out_c = ops[k].imm;
                    return true;
                }
                if (kop == IR_MOV_RR32 || kop == IR_MOV_RR64) {
                    if ((ops[k].r1 & 15u) == reg) {
                        reg = ops[k].r2 & 15u;
                        if ((ops[k].flags & 1u) != 0u) {
                            if (hdr_cross >= 2 || !can_cross_loop_header(k, reg)) return false;
                            hdr_cross++;
                        }
                        continue;
                    }
                } else if (op_written_gprs(ops[k]) & (1u << reg)) {
                    return false;
                }
                if ((ops[k].flags & 1u) != 0u) {
                    if (hdr_cross >= 2 || !can_cross_loop_header(k, reg)) return false;
                    hdr_cross++;
                }
            }
            return false;
        };
        for (uint32_t j = 4u; j < n; j++) {
            uint8_t jop = ops[j].op;
            bool is64_sh = (jop == IR_SHL_CL64 || jop == IR_SHR_CL64 || jop == IR_SAR_CL64);
            bool is32_sh = (jop == IR_SHL_CL32 || jop == IR_SHR_CL32 || jop == IR_SAR_CL32);
            if (!is64_sh && !is32_sh) continue;
            if ((ops[j].flags & 0x31u) != 0u) continue;
            if (!is_src_dead_after(j + 1u, RCX)) continue;
            uint32_t aft = j + 1u;
            while (aft < n && ops[aft].op == IR_NOP) aft++;
            if (aft < n && (ops[aft].op == IR_JCC || ops[aft].op == IR_SETCC)) continue;
            uint64_t mask = is64_sh ? 63ULL : 31ULL;
            uint8_t sh_reg = RCX;
            int mov_k = -1;
            int scanned = 0;
            for (int k = (int)j - 1; k >= 3 && scanned < 16; k--) {
                uint8_t pop = ops[k].op;
                if (pop == IR_NOP) continue;
                scanned++;
                if (is_barrier_or_cf(pop)) break;
                if ((ops[k].flags & 0x30u) != 0u) break;
                if ((pop == IR_AND_RI32 || pop == IR_AND_RI64) && (ops[k].r1 & 15u) == sh_reg &&
                    (ops[k].imm & mask) == mask) {
                    // Only elide if flags from AND are not read by next op
                    uint32_t nxt = (uint32_t)k + 1u;
                    while (nxt < n && ops[nxt].op == IR_NOP) nxt++;
                    if (nxt < n && ops[nxt].op != IR_JCC && ops[nxt].op != IR_SETCC) {
                        ops[k].op = IR_NOP;
                        shift_elided = true;
                    }
                    break;
                }
                if ((pop == IR_AND_RR32 || pop == IR_AND_RR64) && (ops[k].r1 & 15u) == sh_reg) {
                    uint32_t nxt = (uint32_t)k + 1u;
                    while (nxt < n && ops[nxt].op == IR_NOP) nxt++;
                    if (nxt < n && ops[nxt].op != IR_JCC && ops[nxt].op != IR_SETCC) {
                        uint8_t r2 = ops[k].r2 & 15u;
                        uint64_t cval = 0ULL;
                        if (find_const_before(k - 1, r2, cval) && (cval & mask) == mask) {
                            ops[k].op = IR_NOP;
                            shift_elided = true;
                        } else if (r2 != sh_reg && find_const_before(k - 1, sh_reg, cval) && (cval & mask) == mask) {
                            // Wave 32: If we stepped across `MOV RCX, sh_reg` at mov_k and r2 == RCX
                            // (and RCX is unwritten between k and mov_k), NOP both AND and MOV!
                            bool can_nop_both = (mov_k > k && r2 == RCX);
                            if (can_nop_both) {
                                for (int m = k + 1; m < mov_k; m++) {
                                    if (ops[m].op == IR_NOP) continue;
                                    if (op_written_gprs(ops[m]) & (1u << RCX)) { can_nop_both = false; break; }
                                }
                            }
                            if (can_nop_both) {
                                ops[k].op = IR_NOP;
                                ops[mov_k].op = IR_NOP;
                            } else {
                                ops[k].op = (pop == IR_AND_RR64) ? IR_MOV_RR64 : IR_MOV_RR32;
                                ops[k].r1 = sh_reg;
                                ops[k].r2 = r2;
                                ops[k].imm = 0ULL;
                            }
                            shift_elided = true;
                        }
                    }
                    break;
                }
                if ((pop == IR_MOV_RR64 || pop == IR_MOV_RR32) && (ops[k].r1 & 15u) == sh_reg) {
                    uint8_t nsrc = ops[k].r2 & 15u;
                    if (nsrc != RSP && nsrc != RBP && nsrc != sh_reg && is_src_dead_after((uint32_t)k + 1u, nsrc)) {
                        if (sh_reg == RCX && mov_k < 0) mov_k = k;
                        else mov_k = -2;
                        sh_reg = nsrc;
                        if ((ops[k].flags & 1u) != 0u) break;
                        continue;
                    }
                    break;
                }
                if (op_touched_gprs(ops[k]) & (1u << sh_reg)) break;
                if ((ops[k].flags & 1u) != 0u) break;
            }
        }
        if (shift_elided) run_local_dce();

        // 1b) Wave 22/33: Fold adjacent ADD_RI/SUB_RI (64 & 32-bit) and IR_LEA immediate chains
        // (`add r1, #d1; add r1, #d2` -> `add r1, #(d1+d2)` and `lea r1, [r2+d1]; add/lea r1, #d2` -> `lea r1, [r2+d1+d2]`)
        for (uint32_t j = 3u; j + 1u < n; j++) {
            uint8_t op1 = ops[j].op;
            bool is32_1 = (op1 == IR_ADD_RI32 || op1 == IR_SUB_RI32);
            if (op1 != IR_ADD_RI64 && op1 != IR_SUB_RI64 && op1 != IR_LEA && !is32_1) continue;
            if (op1 == IR_LEA && (ops[j].r2 & 15u) == RBP) continue; // preserve exact RBP-relative stack escape base (e.g. va_arg GP save area!)
            if ((ops[j].flags & 0x30u) != 0u) continue;
            uint8_t r1 = ops[j].r1 & 15u;
            if (r1 == RSP || r1 == RBP) continue;
            uint32_t k = j + 1u;
            int skip = 0;
            bool found_k = false;
            while (k < n && skip < 8) {
                uint8_t kop = ops[k].op;
                if (kop == IR_NOP) { k++; continue; }
                if ((ops[k].flags & 0x31u) != 0u) break;
                if (!is32_1 && (kop == IR_ADD_RI64 || kop == IR_SUB_RI64) && (ops[k].r1 & 15u) == r1) {
                    found_k = true;
                    break;
                }
                if (is32_1 && (kop == IR_ADD_RI32 || kop == IR_SUB_RI32) && (ops[k].r1 & 15u) == r1) {
                    found_k = true;
                    break;
                }
                if (op1 == IR_LEA && kop == IR_LEA && (ops[k].r2 & 15u) == r1) {
                    found_k = true;
                    break;
                }
                if (is_barrier_or_cf(kop) || kop == IR_JCC || kop == IR_SETCC ||
                    (op_touched_gprs(ops[k]) & (1u << r1)) != 0u) break;
                k++;
                skip++;
            }
            if (!found_k) continue;
            uint8_t op2 = ops[k].op;
            if (is32_1 && (op2 == IR_ADD_RI32 || op2 == IR_SUB_RI32) && (ops[k].r1 & 15u) == r1) {
                uint32_t nxt = k + 1u;
                while (nxt < n && ops[nxt].op == IR_NOP) nxt++;
                if (nxt < n && (ops[nxt].op == IR_JCC || ops[nxt].op == IR_SETCC)) continue;
                int64_t d1 = (op1 == IR_SUB_RI32) ? -(int64_t)(int32_t)ops[j].imm : (int64_t)(int32_t)ops[j].imm;
                int64_t d2 = (op2 == IR_SUB_RI32) ? -(int64_t)(int32_t)ops[k].imm : (int64_t)(int32_t)ops[k].imm;
                int64_t sum = (int64_t)(int32_t)((uint32_t)(d1 + d2));
                if (sum < -0x7FFF0000LL || sum > 0x7FFF0000LL) continue;
                if (sum == 0LL) {
                    ops[j].op = IR_MOV_RR32; ops[j].r2 = r1; ops[j].imm = 0ULL;
                    ops[k].op = IR_NOP;
                } else if (sum > 0LL) {
                    ops[j].op = IR_ADD_RI32; ops[j].imm = (uint64_t)sum;
                    ops[k].op = IR_NOP;
                } else {
                    ops[j].op = IR_SUB_RI32; ops[j].imm = (uint64_t)(-sum);
                    ops[k].op = IR_NOP;
                }
            } else if (!is32_1 && (op2 == IR_ADD_RI64 || op2 == IR_SUB_RI64) && (ops[k].r1 & 15u) == r1) {
                // Ensure flags from op2 are not consumed by a following JCC/SETCC
                uint32_t nxt = k + 1u;
                while (nxt < n && ops[nxt].op == IR_NOP) nxt++;
                if (nxt < n && (ops[nxt].op == IR_JCC || ops[nxt].op == IR_SETCC)) continue;
                int64_t d1 = (op1 == IR_SUB_RI64) ? -(int64_t)(int32_t)ops[j].imm : (int64_t)(int32_t)ops[j].imm;
                int64_t d2 = (op2 == IR_SUB_RI64) ? -(int64_t)(int32_t)ops[k].imm : (int64_t)(int32_t)ops[k].imm;
                if ((int64_t)ops[j].imm != (int64_t)(int32_t)ops[j].imm ||
                    (int64_t)ops[k].imm != (int64_t)(int32_t)ops[k].imm) continue;
                int64_t sum = d1 + d2;
                if (sum < -0x7FFF0000LL || sum > 0x7FFF0000LL) continue;
                if (op1 == IR_LEA) {
                    ops[j].imm = (uint64_t)(int64_t)(int32_t)sum;
                    ops[k].op = IR_NOP;
                } else {
                    if (sum == 0LL) {
                        ops[j].op = IR_NOP;
                        ops[k].op = IR_NOP;
                    } else if (sum > 0LL) {
                        ops[j].op = IR_ADD_RI64;
                        ops[j].imm = (uint64_t)sum;
                        ops[k].op = IR_NOP;
                    } else {
                        ops[j].op = IR_SUB_RI64;
                        ops[j].imm = (uint64_t)(-sum);
                        ops[k].op = IR_NOP;
                    }
                }
            } else if (op1 == IR_LEA && op2 == IR_LEA && (ops[k].r2 & 15u) == r1) {
                uint8_t dst2 = ops[k].r1 & 15u;
                if (dst2 == RSP || dst2 == RBP) continue;
                int64_t d1 = (int64_t)(int32_t)ops[j].imm;
                int64_t d2 = (int64_t)(int32_t)ops[k].imm;
                int64_t sum = d1 + d2;
                if (sum < -0x7FFF0000LL || sum > 0x7FFF0000LL) continue;
                if (dst2 == r1 || is_src_dead_after(k + 1u, r1)) {
                    ops[k].r2 = ops[j].r2;
                    ops[k].imm = (uint64_t)(int64_t)(int32_t)sum;
                    ops[j].op = IR_NOP;
                }
            }
        }

        // 2) Backward Copy-Coalescing: `pure_def src, ...; ...; MOV_RR64/32 dst, src [; TEST/CMP src]` -> `pure_def dst, ... [; TEST/CMP dst]`
        for (uint32_t j = 4u; j < n; j++) {
            uint8_t jop = ops[j].op;
            // Wave 29: Eliminate redundant narrow-extend (`uxtb/uxth/sxtb/sxth`) immediately before narrow store (`strb/strh`)
            if ((jop == IR_MOV_MR8 || jop == IR_MOV_MR16) && (ops[j].flags & 0x31u) == 0u) {
                uint8_t sval = ops[j].r2 & 15u;
                uint8_t sbase = ops[j].r1 & 15u;
                if (sval != sbase && sval != RSP && sval != RBP && is_src_dead_after(j + 1u, sval)) {
                    int k = (int)j - 1;
                    while (k >= 3 && ops[k].op == IR_NOP) k--;
                    if (k >= 3 && (ops[k].flags & 0x30u) == 0u && (ops[k].r1 & 15u) == sval) {
                        uint8_t kop = ops[k].op;
                        uint8_t ksrc = ops[k].r2 & 15u;
                        bool ok_ext = (jop == IR_MOV_MR8)
                            ? (kop == IR_MOVZX_RR8 || kop == IR_MOVSX_RR8 || kop == IR_MOVZX_RR16 || kop == IR_MOVSX_RR16 || kop == IR_MOV_RR32 || kop == IR_MOVSXD_RR)
                            : (kop == IR_MOVZX_RR16 || kop == IR_MOVSX_RR16 || kop == IR_MOV_RR32 || kop == IR_MOVSXD_RR);
                        if (ok_ext && ksrc != RSP && ksrc != RBP) {
                            ops[j].r2 = ksrc;
                            ops[k].op = IR_NOP;
                        }
                    }
                }
                continue;
            }
            if (jop != IR_MOV_RR64 && jop != IR_MOV_RR32) continue;
            if ((ops[j].flags & 0x31u) != 0u) continue;
            uint8_t dst = ops[j].r1 & 15u;
            uint8_t src = ops[j].r2 & 15u;
            if (dst == src || dst == RSP || dst == RBP || src == RSP || src == RBP) continue;
            int32_t cmp_fix_idx = -1;
            if (!is_src_dead_after(j + 1u, src)) {
                uint32_t m = j + 1u;
                while (m < n && ops[m].op == IR_NOP) {
                    if ((ops[m].flags & 1u) != 0u) { m = n; break; }
                    m++;
                }
                if (m < n && (ops[m].flags & 0x31u) == 0u) {
                    uint8_t mop = ops[m].op;
                    bool m32 = (mop == IR_TEST_RR32 || mop == IR_CMP_RI32 || mop == IR_CMP_RR32);
                    bool m64 = (mop == IR_TEST_RR64 || mop == IR_CMP_RI64 || mop == IR_CMP_RR64);
                    bool m_has_r2 = (mop == IR_TEST_RR32 || mop == IR_TEST_RR64 || mop == IR_CMP_RR32 || mop == IR_CMP_RR64);
                    if ((m32 || (jop == IR_MOV_RR64 && m64)) &&
                        ((ops[m].r1 & 15u) == src || (m_has_r2 && (ops[m].r2 & 15u) == src)) &&
                        is_src_dead_after(m + 1u, src)) {
                        cmp_fix_idx = (int32_t)m;
                    }
                }
                if (cmp_fix_idx < 0) continue;
            }

            int lim = (j > 19u) ? (int)(j - 16u) : 3;
            for (int k = (int)j - 1; k >= lim; k--) {
                const IrOp& ok = ops[k];
                uint8_t kop = ok.op;
                if (kop == IR_NOP) continue;
                if (is_barrier_or_cf(kop)) break;
                bool is_pure_def = false;
                if ((ok.r1 & 15u) == src && (ok.flags & 0x30u) == 0u) {
                    if (jop == IR_MOV_RR64) {
                        is_pure_def =
                            (kop == IR_MOV_RM64 || kop == IR_MOV_RM32 || kop == IR_MOVSXD_RM ||
                             kop == IR_MOVZX_RM8 || kop == IR_MOVZX_RM16 || kop == IR_MOVSX_RM8 || kop == IR_MOVSX_RM16 ||
                             kop == IR_LEA || kop == IR_LEA_RIP_RELOC || kop == IR_MOV_RIP_GOT || kop == IR_MOV_SYM_32S ||
                             kop == IR_MOV_RI64 || kop == IR_MOV_RI32 ||
                             kop == IR_MOV_RR64 || kop == IR_MOV_RR32 || kop == IR_MOVSXD_RR ||
                             kop == IR_MOVZX_RR8 || kop == IR_MOVZX_RR16 || kop == IR_MOVSX_RR8 || kop == IR_MOVSX_RR16 ||
                             kop == IR_CVTTSD2SI64 || kop == IR_CVTTSS2SI64 || kop == IR_MOVQ_RX || kop == IR_MOVD_RX);
                    } else {
                        is_pure_def =
                            (kop == IR_MOV_RM32 || kop == IR_MOVZX_RM8 || kop == IR_MOVZX_RM16 ||
                             kop == IR_MOV_RI32 || kop == IR_MOV_RR32 ||
                             kop == IR_MOVZX_RR8 || kop == IR_MOVZX_RR16 || kop == IR_MOVD_RX);
                    }
                }
                if (is_pure_def) {
                    ops[k].r1 = dst;
                    ops[j].op = IR_NOP;
                    if (cmp_fix_idx >= 0) {
                        IrOp& om = ops[cmp_fix_idx];
                        if ((om.r1 & 15u) == src) om.r1 = dst;
                        if ((om.op == IR_TEST_RR32 || om.op == IR_TEST_RR64 ||
                             om.op == IR_CMP_RR32 || om.op == IR_CMP_RR64) &&
                            (om.r2 & 15u) == src) om.r2 = dst;
                    }
                    break;
                }
                uint16_t tg = op_touched_gprs(ok);
                if (tg & ((1u << dst) | (1u << src))) break;
                if ((ok.flags & 1u) != 0u) break;
            }
        }
    }

    // Pass D2.5 (Wave 34): Zero-Growth In-Place Loop Inversion / Rotation (`while`/`for` 2->1 branch/iter!)
    // Runs ONLY on final post-O3 cleanup (`lower_push_pop == true`) so Stage 0/O3 LICM and NEON auto-vectorization
    // still see canonical top-tested loops first!
    // Case 1 (L_exit == after_B):
    //   `[H..J-1: cond][J: JCC exit_cc, L_exit][J+1..B-1: body][B: JMP H]`
    //   -> `[H: JMP (B-C)][H+1..B-C-1: body][B-C..B-1: cond][B: JCC (exit_cc^1), H+1]`
    // Case 2 (L_exit != after_B, e.g. loop inside an if-then before else) when an untargeted IR_NOP exists in body:
    //   Drops 1 IR_NOP in body to fit trailing `[B: JMP L_exit]` with zero code growth!
    if (lower_push_pop) {
        auto lr_next_non_nop = [&](uint32_t idx) -> uint32_t {
            while (idx < n && ops[idx].op == IR_NOP) idx++;
            return idx;
        };
        for (uint32_t B = 6u; B < n; B++) {
            if (ops[B].op != IR_JMP) continue;
            uint32_t H = (uint32_t)ops[B].imm;
            if (H < 4u || H >= B) continue;
            uint32_t after_B = lr_next_non_nop(B + 1u);
            if (after_B >= n) continue;

            // Find first exit JCC in [H .. min(H+16, B-2)] targeting outside [H..B]
            uint32_t J = 0u;
            uint32_t L_exit = 0u;
            uint32_t max_J = (H + 16u < B) ? (H + 16u) : (B - 1u);
            bool bad_hdr = false;
            for (uint32_t k = H; k <= max_J; k++) {
                uint8_t kop = ops[k].op;
                if (kop == IR_SW_JUMPTABLE || kop == IR_SW_JT_DEFAULT || kop == IR_SW_JT_ENTRY ||
                    kop == IR_CLABEL || kop == IR_INLINE_ASM || kop == IR_RAW_BYTES) { bad_hdr = true; break; }
                if (kop == IR_JCC && ops[k].r1 <= 0xFu && ops[k].imm < n) {
                    uint32_t tgt = lr_next_non_nop((uint32_t)ops[k].imm);
                    if (tgt < H || tgt > B) {
                        J = k;
                        L_exit = tgt;
                        break;
                    }
                }
            }
            if (bad_hdr || J == 0u || J <= H || J + 1u >= B) continue;
            uint32_t C = J - H;
            uint32_t M = B - J - 1u;
            if (C == 0u || C > 16u || M == 0u) continue;
            bool need_exit_jmp = (L_exit != after_B);
            if (need_exit_jmp && M < 2u) continue;

            // Verify: (a) no switch-JT / clabel / raw asm anywhere in [H..B]
            //         (b) no branch anywhere outside [H..B] targets (H..B]
            //         (c) no branch anywhere targets J itself
            //         (d) every branch inside [H..J-1] targets only [H..J-1], J+1, or outside [H..B]
            bool ok = true;
            for (uint32_t k = H; k <= B; k++) {
                uint8_t kop = ops[k].op;
                if (kop == IR_SW_JUMPTABLE || kop == IR_SW_JT_DEFAULT || kop == IR_SW_JT_ENTRY ||
                    kop == IR_CLABEL || kop == IR_INLINE_ASM || kop == IR_RAW_BYTES) { ok = false; break; }
            }
            if (!ok) continue;

            // If Case 2, find a candidate IR_NOP inside body [J+1 .. B-1] (preferring the last one)
            uint32_t k_nop = 0xFFFFFFFFu;
            if (need_exit_jmp) {
                for (uint32_t k = B - 1u; k > J; k--) {
                    if (ops[k].op == IR_NOP) { k_nop = k; break; }
                }
                if (k_nop == 0xFFFFFFFFu) continue;
            }

            for (uint32_t k = 0u; k < n && ok; k++) {
                if (!is_branch_target_op(ops[k].op) || ops[k].imm >= n) continue;
                uint32_t bt = (uint32_t)ops[k].imm;
                if (bt == J || (need_exit_jmp && bt == k_nop)) { ok = false; break; }
                if (k < H || k > B) {
                    if (bt > H && bt <= B) { ok = false; break; }
                } else if (k >= H && k < J) {
                    // Internal branch in cond: allow targets in [H..J-1], J+1 (short-circuit into body), or outside [H..B]
                    if (bt >= J && bt <= B && bt != J + 1u) { ok = false; break; }
                }
            }
            if (!ok) continue;

            uint8_t exit_cc = ops[J].r1;
            IrOp cond_buf[16];
            for (uint32_t k = 0u; k < C; k++) cond_buf[k] = ops[H + k];

            if (!need_exit_jmp) {
                // Case 1: L_exit == after_B (fallthrough after B is exit)
                uint32_t new_cond = B - C; // == H + 1 + M
                for (uint32_t k = 0u; k < M; k++) ops[H + 1u + k] = ops[J + 1u + k];
                for (uint32_t k = 0u; k < C; k++) ops[new_cond + k] = cond_buf[k];
                ops[H] = IrOp{IR_JMP, 0u, 0u, 0u, 0u, (uint64_t)new_cond};
                ops[B] = IrOp{IR_JCC, (uint8_t)(exit_cc ^ 1u), 0u, 0u, 0u, (uint64_t)(H + 1u)};

                for (uint32_t k = H + 1u; k < new_cond; k++) {
                    if (!is_branch_target_op(ops[k].op) || ops[k].imm >= n) continue;
                    uint32_t bt = (uint32_t)ops[k].imm;
                    if (bt == H || bt == B) ops[k].imm = new_cond;
                    else if (bt > J && bt < B) ops[k].imm = bt - C;
                    else if (bt > H && bt < J) ops[k].imm = bt + (M + 1u);
                }
                for (uint32_t k = new_cond; k < B; k++) {
                    if (!is_branch_target_op(ops[k].op) || ops[k].imm >= n) continue;
                    uint32_t bt = (uint32_t)ops[k].imm;
                    if (bt == J + 1u) ops[k].imm = H + 1u;
                    else if (bt >= H && bt < J) ops[k].imm = bt + (M + 1u);
                }
            } else {
                // Case 2: L_exit != after_B, drop untargeted k_nop in [J+1 .. B-1] to place [B: JMP L_exit]
                uint32_t new_cond = H + M; // == B - 1 - C
                uint32_t w = H + 1u;
                for (uint32_t k = J + 1u; k < B; k++) {
                    if (k == k_nop) continue;
                    ops[w++] = ops[k];
                }
                for (uint32_t k = 0u; k < C; k++) ops[new_cond + k] = cond_buf[k];
                ops[H] = IrOp{IR_JMP, 0u, 0u, 0u, 0u, (uint64_t)new_cond};
                ops[B - 1u] = IrOp{IR_JCC, (uint8_t)(exit_cc ^ 1u), 0u, 0u, 0u, (uint64_t)(H + 1u)};
                ops[B] = IrOp{IR_JMP, 0u, 0u, 0u, 0u, (uint64_t)L_exit};

                for (uint32_t k = H + 1u; k < new_cond; k++) {
                    if (!is_branch_target_op(ops[k].op) || ops[k].imm >= n) continue;
                    uint32_t bt = (uint32_t)ops[k].imm;
                    if (bt == H || bt == B) ops[k].imm = new_cond;
                    else if (bt > J && bt < k_nop) ops[k].imm = bt - C;
                    else if (bt > k_nop && bt < B) ops[k].imm = bt - C - 1u;
                    else if (bt > H && bt < J) ops[k].imm = bt + M;
                }
                for (uint32_t k = new_cond; k < B - 1u; k++) {
                    if (!is_branch_target_op(ops[k].op) || ops[k].imm >= n) continue;
                    uint32_t bt = (uint32_t)ops[k].imm;
                    if (bt == J + 1u) ops[k].imm = H + 1u;
                    else if (bt >= H && bt < J) ops[k].imm = bt + M;
                }
            }
        }
    }

    // Pass D3: Jump-to-jump threading + JCC/JMP branch inversion + fallthrough JMP elimination.
    // Eliminates redundant unconditional branches (`jcc L_next; jmp L_tgt -> jcc !cc, L_tgt`
    // and `jmp L_next -> nop`), cutting dynamic branch count and branch-predictor pressure.
    {
        auto next_non_nop = [&](uint32_t idx) -> uint32_t {
            while (idx < n && ops[idx].op == IR_NOP) idx++;
            return idx;
        };
        // Wave 33: 3-iteration fixpoint jump threading (up to 16 hops) + JCC/JMP inversion
        for (int d3_it = 0; d3_it < 3; d3_it++) {
            bool d3_changed = false;
            // 1) Thread IR_JMP / IR_JCC through unconditional IR_JMP chains (up to 16 hops)
            for (uint32_t i = 3u; i < n; i++) {
                uint8_t op = ops[i].op;
                if ((op != IR_JMP && op != IR_JCC) || ops[i].imm >= n) continue;
                uint32_t orig = (uint32_t)ops[i].imm;
                uint32_t cur = next_non_nop(orig);
                for (int hop = 0; hop < 16 && cur < n && ops[cur].op == IR_JMP && ops[cur].imm < n; hop++) {
                    uint32_t nxt = next_non_nop((uint32_t)ops[cur].imm);
                    if (nxt == cur || nxt == orig) break;
                    cur = nxt;
                }
                if (cur < n && cur != orig) { ops[i].imm = cur; d3_changed = true; }
            }
            // 2) Refresh exact branch-target flags before mutating fallthrough/inverted jumps
            for (uint32_t i = 0u; i < n; i++) ops[i].flags &= ~1u;
            for (uint32_t i = 0u; i < n; i++) {
                if (is_branch_target_op(ops[i].op) && ops[i].imm < n) {
                    ops[(uint32_t)ops[i].imm].flags |= 1u;
                }
            }
            // 3) Invert `JCC cc, L_next; JMP L_tgt` -> `JCC (cc^1), L_tgt` and drop fallthrough `JMP L_next`
            for (uint32_t i = 3u; i < n; i++) {
                uint8_t op = ops[i].op;
                if (op == IR_JMP && ops[i].imm < n) {
                    uint32_t eff_t = next_non_nop((uint32_t)ops[i].imm);
                    uint32_t nxt = next_non_nop(i + 1u);
                    if (eff_t == nxt) {
                        ops[i].op = IR_NOP;
                        d3_changed = true;
                    }
                } else if (op == IR_JCC && ops[i].imm < n && ops[i].r1 <= 0xFu) {
                    uint32_t eff_t = next_non_nop((uint32_t)ops[i].imm);
                    uint32_t j = next_non_nop(i + 1u);
                    if (eff_t == j) {
                        ops[i].op = IR_NOP;
                        d3_changed = true;
                    } else if (j < n && ops[j].op == IR_JMP && ops[j].imm < n &&
                               (ops[j].flags & 1u) == 0u) {
                        uint32_t after_j = next_non_nop(j + 1u);
                        if (eff_t == after_j) {
                            ops[i].r1 = (uint8_t)(ops[i].r1 ^ 1u);
                            ops[i].imm = ops[j].imm;
                            ops[j].op = IR_NOP;
                            d3_changed = true;
                        }
                    }
                }
            }
            if (!d3_changed) break;
        }
    }

    // Pass E: Prune unused callee-saved regs from fm.used_callee_mask + compact IR_NOPs in-place
    uint16_t used_gprs = 0u;
    uint32_t nop_cnt = 0u;
    bool has_asm_or_raw = false;
    for (uint32_t i = 3u; i < n; i++) {
        uint8_t op = ops[i].op;
        if (op == IR_NOP) { nop_cnt++; continue; }
        if (op == IR_LEAVE || op == IR_RET || op == IR_CALL_SYM) continue;
        if (op == IR_CALL_R64) { used_gprs |= (uint16_t)(1u << (ops[i].r1 & 15u)); continue; }
        if (op == IR_INLINE_ASM || op == IR_RAW_BYTES) has_asm_or_raw = true;
        used_gprs |= op_touched_gprs(ops[i]);
    }
    if (!has_asm_or_raw) {
        uint8_t new_cmask = 0u;
        for (int b = 0; b < 5; b++) {
            if ((fm.used_callee_mask & (1u << b)) && (used_gprs & (1u << CALLEE_GPRS[b])))
                new_cmask |= (uint8_t)(1u << b);
        }
        fm.used_callee_mask = new_cmask;
    }

    // Pass D2: Non-escaped stack frame compaction (re-packs surviving [RBP, -off] slots tightly
    // and shrinks ops[2].imm + updates callee_save_base, unlocking inlining for functions like ZSTD_hashPtr!)
    if (!has_asm_or_raw && n <= 3584u) {
        bool can_compact = true;
        int32_t c_disp[64];
        uint8_t c_sz[64];
        int nc_slots = 0;
        for (uint32_t i = 3u; i < n; i++) {
            const IrOp& o = ops[i];
            uint8_t op = o.op;
            if (op == IR_NOP) continue;
            if ((op == IR_LEA && (o.r2 & 15u) == RBP) ||
                (op == IR_MOV_RR64 && (o.r2 & 15u) == RBP) ||
                (op == IR_VLD128 && (o.r2 & 15u) == RBP) ||
                (op == IR_VST128 && (o.r1 & 15u) == RBP)) {
                can_compact = false; break;
            }
            bool is_ld = is_rbp_mem_load_or_lea(op) && op != IR_LEA && (o.r2 & 15u) == RBP;
            bool is_st = is_rbp_mem_store(op) && (o.r1 & 15u) == RBP;
            if (is_ld || is_st) {
                if ((o.flags & 0x30u) != 0u) { can_compact = false; break; }
                int32_t d = (int32_t)(int64_t)o.imm;
                if (d >= 0) continue; // incoming stack args [RBP + >=16] untouched
                uint8_t sz = rbp_mem_op_size(op);
                if (sz == 0u) { can_compact = false; break; }
                int found = -1;
                for (int k = 0; k < nc_slots; k++) {
                    if (c_disp[k] == d) {
                        if (sz > c_sz[k]) c_sz[k] = sz;
                        found = k; break;
                    }
                    if (d < c_disp[k] + (int32_t)c_sz[k] && c_disp[k] < d + (int32_t)sz) {
                        can_compact = false; break;
                    }
                }
                if (!can_compact) break;
                if (found < 0) {
                    if (nc_slots >= 64) { can_compact = false; break; }
                    c_disp[nc_slots] = d;
                    c_sz[nc_slots]   = sz;
                    nc_slots++;
                }
            }
        }
        if (can_compact) {
            uint32_t new_local_frame = (((uint32_t)nc_slots * 8u) + 15u) & ~15u;
            uint32_t nsave = (uint32_t)__popc((unsigned)fm.used_callee_mask);
            uint32_t save_bytes = ((nsave * 8u) + 15u) & ~15u;
            uint64_t new_total = (uint64_t)(new_local_frame + save_bytes);
            if (new_total < ops[2].imm) {
                for (uint32_t i = 3u; i < n; i++) {
                    IrOp& o = ops[i];
                    uint8_t op = o.op;
                    if (op == IR_NOP) continue;
                    bool is_ld = is_rbp_mem_load_or_lea(op) && op != IR_LEA && (o.r2 & 15u) == RBP;
                    bool is_st = is_rbp_mem_store(op) && (o.r1 & 15u) == RBP;
                    if (is_ld || is_st) {
                        int32_t d = (int32_t)(int64_t)o.imm;
                        if (d >= 0) continue;
                        for (int k = 0; k < nc_slots; k++) {
                            if (c_disp[k] == d) {
                                o.imm = (uint64_t)(int64_t)(-(int32_t)((k + 1) * 8));
                                break;
                            }
                        }
                    }
                }
                if (nsave > 0u) fm.callee_save_base = -(int32_t)(new_local_frame + 8u);
                ops[2].imm = new_total;
            }
        }
    }

    // Wave 11B: Final-stage lowering of remaining balanced IR_PUSH/IR_POP pairs
    // to unique 8-byte [RBP, -slot] slots (SESE multi-pred + nested + all-or-nothing gate
    // when cur_fsz >= 256 so SP==FP-fsz invariance unlocks cleanly with ZERO sub17 regressions!)
    if (lower_push_pop) {
        uint32_t cur_fsz = (uint32_t)((ops[2].imm + 15ULL) & ~15ULL);
        bool has_other_rsp_write = false;
        uint32_t total_pushes = 0u, total_pops = 0u;
        for (uint32_t i = 3u; i < n; i++) {
            uint8_t op = ops[i].op;
            if (op == IR_PUSH) { total_pushes++; continue; }
            if (op == IR_POP)  { total_pops++; continue; }
            // Wave 13A: Skip exact 4-op dynamic align-wrap prefix and 1-op restore (no-ops on AArch64!)
            if (i + 3u < n &&
                ops[i].op == IR_MOV_RR64 && (ops[i].r1 & 15u) == R11 && (ops[i].r2 & 15u) == RSP &&
                ops[i + 1u].op == IR_SUB_RI64 && (ops[i + 1u].r1 & 15u) == RSP && ops[i + 1u].imm == 16ULL &&
                ops[i + 2u].op == IR_AND_RI64 && (ops[i + 2u].r1 & 15u) == RSP && ops[i + 2u].imm == 0xFFFFFFFFFFFFFFF0ULL &&
                ops[i + 3u].op == IR_MOV_MR64 && (ops[i + 3u].r1 & 15u) == RSP && (ops[i + 3u].r2 & 15u) == R11 && ops[i + 3u].imm == 0ULL) {
                i += 3u;
                continue;
            }
            if (op == IR_MOV_RM64 && (ops[i].r1 & 15u) == RSP && (ops[i].r2 & 15u) == RSP && ops[i].imm == 0ULL) {
                continue;
            }
            // Wave 13B: Skip balanced same-BB `sub rsp, K ... add rsp, K` call-arg windows!
            if (op == IR_SUB_RI64 && (ops[i].r1 & 15u) == RSP && ops[i].imm > 0ULL) {
                bool paired = false;
                uint64_t K = ops[i].imm;
                uint32_t lim_sp = (i + 64u < n) ? (i + 64u) : n;
                for (uint32_t j = i + 1u; j < lim_sp; j++) {
                    if (is_tgt(j)) break;
                    uint8_t jop = ops[j].op;
                    if (jop == IR_NOP) continue;
                    if (jop == IR_ADD_RI64 && (ops[j].r1 & 15u) == RSP && ops[j].imm == K) {
                        paired = true;
                        i = j;
                        break;
                    }
                    if (jop == IR_JMP || jop == IR_JCC || jop == IR_RET || jop == IR_LEAVE ||
                        jop == IR_PUSH || jop == IR_POP || jop == IR_INLINE_ASM || jop == IR_RAW_BYTES ||
                        jop == IR_PROLOGUE_SUB_RSP) break;
                    if ((jop == IR_SUB_RR64 || jop == IR_ADD_RR64 || jop == IR_SUB_RI64 || jop == IR_ADD_RI64 ||
                         jop == IR_AND_RI64 || jop == IR_MOV_RR64 || jop == IR_MOV_RM64 || jop == IR_LEA) &&
                        (ops[j].r1 & 15u) == RSP) break;
                }
                if (paired) continue;
            }
            if (op == IR_INLINE_ASM || op == IR_RAW_BYTES || op == IR_PROLOGUE_SUB_RSP) {
                has_other_rsp_write = true;
            } else if ((op == IR_SUB_RR64 || op == IR_ADD_RR64 || op == IR_SUB_RI64 || op == IR_ADD_RI64 ||
                        op == IR_AND_RI64 || op == IR_MOV_RR64 || op == IR_MOV_RM64 || op == IR_LEA) &&
                       (ops[i].r1 & 15u) == RSP) {
                has_other_rsp_write = true;
            }
        }
        bool can_try = (total_pushes > 0u && total_pushes == total_pops && total_pushes <= 256u) &&
                       !(cur_fsz >= 256u && has_other_rsp_write);
        if (can_try) {
            struct PushPair { uint16_t pi, pj; uint16_t peeks[4]; uint8_t n_peeks; uint8_t spans_call; };
            PushPair pairs[256];
            uint32_t n_pairs = 0u;
            for (uint32_t i = 3u; i < n; i++) {
                if (ops[i].op != IR_PUSH) continue;
                uint8_t src = ops[i].r1 & 15u;
                if (src == RSP || src == RBP) continue;
                int32_t depth = 1;
                int32_t pop_j = -1;
                uint32_t max_br = 0u;
                bool ok = true;
                bool in_align_wrap = false;
                bool spans_unwrapped_call = false;
                uint16_t peeks[4];
                uint8_t n_peeks = 0u;
                uint32_t lim = (i + 1024u < n) ? (i + 1024u) : n;
                for (uint32_t j = i + 1u; j < lim; j++) {
                    uint8_t jop = ops[j].op;
                    if (is_tgt(j) && in_align_wrap) { ok = false; break; }
                    if (jop == IR_NOP) continue;
                    if (jop == IR_PUSH) { depth++; continue; }
                    if (jop == IR_POP) {
                        depth--;
                        if (depth == 0) { pop_j = (int32_t)j; break; }
                        continue;
                    }
                    if (jop == IR_RET || jop == IR_LEAVE || jop == IR_UD2 ||
                        jop == IR_INLINE_ASM || jop == IR_RAW_BYTES || jop == IR_CLABEL ||
                        is_sw_jt_op(jop) || (ops[j].flags & 0x30u) != 0u) {
                        ok = false; break;
                    }
                    if (jop == IR_JMP || jop == IR_JCC) {
                        if (in_align_wrap) { ok = false; break; }
                        uint32_t bt = (uint32_t)ops[j].imm;
                        if (bt <= i || bt >= lim) { ok = false; break; }
                        if (bt > max_br) max_br = bt;
                        continue;
                    }
                    if (!in_align_wrap && j + 3u < lim &&
                        ops[j].op == IR_MOV_RR64 && (ops[j].r1 & 15u) == R11 && (ops[j].r2 & 15u) == RSP &&
                        ops[j + 1u].op == IR_SUB_RI64 && (ops[j + 1u].r1 & 15u) == RSP && ops[j + 1u].imm == 16ULL &&
                        ops[j + 2u].op == IR_AND_RI64 && (ops[j + 2u].r1 & 15u) == RSP && ops[j + 2u].imm == 0xFFFFFFFFFFFFFFF0ULL &&
                        ops[j + 3u].op == IR_MOV_MR64 && (ops[j + 3u].r1 & 15u) == RSP && (ops[j + 3u].r2 & 15u) == R11 && ops[j + 3u].imm == 0ULL) {
                        in_align_wrap = true;
                        j += 3u;
                        continue;
                    }
                    if (in_align_wrap && jop == IR_MOV_RM64 &&
                        (ops[j].r1 & 15u) == RSP && (ops[j].r2 & 15u) == RSP && ops[j].imm == 0ULL) {
                        in_align_wrap = false;
                        continue;
                    }
                    if (jop == IR_CALL_SYM || jop == IR_CALL_R64) {
                        if (!in_align_wrap) {
                            if (has_other_rsp_write) { ok = false; break; }
                            spans_unwrapped_call = true;
                        }
                        continue;
                    }
                    if (!in_align_wrap && depth == 1 &&
                        (jop == IR_MOV_RM64 || jop == IR_MOV_RM32) &&
                        (ops[j].r2 & 15u) == RSP && ops[j].imm == 0ULL &&
                        (ops[j].r1 & 15u) != RSP && (ops[j].r1 & 15u) != RBP) {
                        if (n_peeks >= 4u) { ok = false; break; }
                        peeks[n_peeks++] = (uint16_t)j;
                        continue;
                    }
                    if (!in_align_wrap && depth > 1 &&
                        (jop == IR_MOV_RM64 || jop == IR_MOV_RM32) &&
                        (ops[j].r2 & 15u) == RSP && (int64_t)ops[j].imm >= 0 &&
                        ops[j].imm < (uint64_t)(depth - 1) * 8ULL &&
                        (ops[j].r1 & 15u) != RSP) {
                        continue;
                    }
                    if (!in_align_wrap && (op_touched_gprs(ops[j]) & (1u << RSP)) != 0u) {
                        ok = false; break;
                    }
                }
                if (ok && !in_align_wrap && pop_j > 0 && max_br <= (uint32_t)pop_j) {
                    // SESE check: no branch outside (i..pop_j) may jump into (i..pop_j]
                    for (uint32_t k = 3u; k < n && ok; k++) {
                        if (k > i && k < (uint32_t)pop_j) continue;
                        if (is_branch_target_op(ops[k].op)) {
                            uint32_t bt = (uint32_t)ops[k].imm;
                            if (bt > i && bt <= (uint32_t)pop_j) ok = false;
                        }
                    }
                    uint8_t dst = ops[pop_j].r1 & 15u;
                    if (ok && dst != RSP && dst != RBP && n_pairs < 256u && pop_j < 65536) {
                        PushPair& pp = pairs[n_pairs++];
                        pp.pi = (uint16_t)i;
                        pp.pj = (uint16_t)pop_j;
                        pp.n_peeks = n_peeks;
                        pp.spans_call = spans_unwrapped_call ? 1u : 0u;
                        for (uint8_t p = 0u; p < n_peeks; p++) pp.peeks[p] = peeks[p];
                    }
                }
            }
            bool unlock_sp = (!has_other_rsp_write && n_pairs == total_pushes &&
                              cur_fsz + n_pairs * 8u + 16u <= 28000u);
            if (unlock_sp || cur_fsz < 256u) {
                uint32_t next_slot = cur_fsz;
                bool grew_frame = false;
                for (uint32_t k = 0u; k < n_pairs; k++) {
                    if (!unlock_sp && (pairs[k].spans_call || next_slot + 8u > 256u)) continue;
                    if (next_slot + 16u > 28000u) break;
                    int32_t sdisp = -(int32_t)(next_slot + 8u);
                    next_slot += 8u;
                    uint8_t src = ops[pairs[k].pi].r1 & 15u;
                    uint8_t dst = ops[pairs[k].pj].r1 & 15u;
                    ops[pairs[k].pi].op  = IR_MOV_MR64;
                    ops[pairs[k].pi].r1  = RBP;
                    ops[pairs[k].pi].r2  = src;
                    ops[pairs[k].pi].imm = (uint64_t)(int64_t)sdisp;
                    for (uint8_t p = 0u; p < pairs[k].n_peeks; p++) {
                        ops[pairs[k].peeks[p]].r2  = RBP;
                        ops[pairs[k].peeks[p]].imm = (uint64_t)(int64_t)sdisp;
                    }
                    ops[pairs[k].pj].op  = IR_MOV_RM64;
                    ops[pairs[k].pj].r1  = dst;
                    ops[pairs[k].pj].r2  = RBP;
                    ops[pairs[k].pj].imm = (uint64_t)(int64_t)sdisp;
                    grew_frame = true;
                }
                if (grew_frame) {
                    ops[2].imm = (uint64_t)((next_slot + 15u) & ~15u);
                    if (d_lowered_flag) d_lowered_flag[jid] = 1u;
                }
            }
        }
    }

    if (nop_cnt > 0u && d_o2n != nullptr && n <= 65536u) {
        uint32_t* map_idx = d_o2n + fm.ir_off;
        uint32_t w = 0u;
        for (uint32_t i = 0u; i < n; i++) {
            map_idx[i] = w;
            if (ops[i].op != IR_NOP) {
                if (w != i) ops[w] = ops[i];
                w++;
            }
        }
        uint32_t end_w = w;
        for (uint32_t i = 0u; i < w; i++) {
            if (is_branch_target_op(ops[i].op)) {
                uint32_t ot = (uint32_t)ops[i].imm;
                if (ot <= n) ops[i].imm = (uint64_t)((ot == n) ? end_w : map_idx[ot]);
            }
        }
        fm.ir_len = w;
        n = w;
    }

    // Always refresh exact branch-target flags bit 0 & single-pred bit 2 (required by AArch64 pair/CSEL/CSNEG fusion!)
    for (uint32_t i = 0u; i < n; i++) ops[i].flags &= ~5u;
    for (uint32_t i = 0u; i < n; i++) {
        if (is_branch_target_op(ops[i].op) && ops[i].imm < n) {
            uint32_t t = (uint32_t)ops[i].imm;
            if ((ops[t].flags & 1u) == 0u) ops[t].flags |= 5u;
            else ops[t].flags &= ~4u;
        }
    }
}

// ============================================================
// STAGE 0 (-O2+): GPU-Parallel Multi-Round IR Function Inliner
// Zero-lock, race-free via IrFuncMeta snapshot + append-only d_ir_arena.
// Inlines small/medium same-TU callees (<= 240 IR ops, <= 512B frame,
// no stack args, no inline asm/indirect calls/self-recursion) directly
// into caller IR before Stage 1-4 optimization!
// ============================================================
struct InlineSymSlot {
    uint32_t tu_id;
    uint32_t sym_id;
    uint32_t jid; // 0xFFFFFFFFu = empty, 0xFFFFFFFEu = ambiguous/poison
};

__device__ __forceinline__ bool can_inline_callee(
    uint32_t callee_jid,
    uint32_t callee_sym_id,
    const IrOp* __restrict__ d_ir_arena,
    const IrFuncMeta* __restrict__ d_meta_snap,
    uint32_t& out_frame_size)
{
    const IrFuncMeta cm = d_meta_snap[callee_jid];
    const uint32_t clen = cm.ir_len;
    if (clen < 5u || clen > 700u) return false;
    const IrOp* cops = d_ir_arena + cm.ir_off;
    if (cops[0].op != IR_PUSH || (cops[0].r1 & 15u) != RBP) return false;
    if (cops[1].op != IR_MOV_RR64 || (cops[1].r1 & 15u) != RBP || (cops[1].r2 & 15u) != RSP) return false;
    if (cops[2].op != IR_PROLOGUE_SUB_RSP) return false;
    uint32_t fsz = (uint32_t)((cops[2].imm + 15ULL) & ~15ULL);
    if (fsz > 2048u) return false;
    if (cops[clen - 2u].op != IR_LEAVE || cops[clen - 1u].op != IR_RET) return false;

    for (uint32_t i = 3u; i < clen; i++) {
        const IrOp& o = cops[i];
        uint8_t op = o.op;
        if ((o.flags & 0x30u) != 0u) return false;
        if (op == IR_INLINE_ASM || op == IR_ASM_BARRIER || op == IR_CLABEL ||
            op == IR_RAW_BYTES || op == IR_UD2 || op == IR_CALL_R64 ||
            op == IR_REP_MOVSB || op == IR_REP_STOSB || op == IR_PROLOGUE_SUB_RSP ||
            is_sw_jt_op(op))
            return false;
        if (op == IR_CALL_SYM && (uint32_t)o.imm == callee_sym_id) return false; // no self-recursion
        // Reject dynamic RSP adjustments (VLA / alloca) — inlining strips IR_LEAVE so RSP would not be restored
        if ((op == IR_SUB_RR64 || op == IR_ADD_RR64) && (o.r1 & 15u) == RSP) return false;
        if (op == IR_RET) {
            if (i < 4u || cops[i - 1u].op != IR_LEAVE) return false;
            continue;
        }
        if (op == IR_LEAVE) {
            if (i + 1u >= clen || cops[i + 1u].op != IR_RET) return false;
            continue;
        }
        if (op == IR_JMP || op == IR_JCC) {
            uint32_t t = (uint32_t)o.imm;
            if (t < 3u || t > clen - 2u) return false;
            continue;
        }
        if (is_rbp_mem_load_or_lea(op)) {
            if ((o.r2 & 15u) == RBP) {
                int32_t disp = (int32_t)(int64_t)o.imm;
                if (disp >= 0 || disp < -(int32_t)fsz) return false; // reject incoming stack args / out-of-frame FP
            }
            if ((o.r1 & 15u) == RBP && op != IR_MOVSD_XM && op != IR_MOVSS_XM) return false;
        } else if (is_rbp_mem_store(op)) {
            if ((o.r1 & 15u) == RBP) {
                int32_t disp = (int32_t)(int64_t)o.imm;
                if (disp >= 0 || disp < -(int32_t)fsz) return false;
            }
            if ((o.r2 & 15u) == RBP && op != IR_MOVSD_MX && op != IR_MOVSS_MX) return false;
        } else {
            uint16_t tg = op_touched_gprs(o);
            if (tg & (1u << RBP)) return false;
        }
    }
    out_frame_size = fsz;
    return true;
}

__global__ void k_build_inline_map(
    const FuncJob* __restrict__ d_jobs,
    uint32_t num_jobs,
    InlineSymSlot* __restrict__ d_ht,
    uint32_t ht_mask)
{
    uint32_t jid = blockIdx.x * blockDim.x + threadIdx.x;
    if (jid >= num_jobs) return;
    uint32_t tu  = d_jobs[jid].tu_id;
    uint32_t sym = d_jobs[jid].sym_id;
    uint32_t h = ((tu * 2654435761u) ^ (sym * 2246822519u)) & ht_mask;
    for (uint32_t p = 0; p <= ht_mask; p++) {
        uint32_t slot = (h + p) & ht_mask;
        uint32_t prev = atomicCAS(&d_ht[slot].jid, 0xFFFFFFFFu, jid);
        if (prev == 0xFFFFFFFFu) {
            d_ht[slot].tu_id  = tu;
            d_ht[slot].sym_id = sym;
            return;
        }
        // Check if another thread inserted the exact same (tu_id, sym_id)
        if (prev != 0xFFFFFFFEu && d_jobs[prev].tu_id == tu && d_jobs[prev].sym_id == sym) {
            atomicExch(&d_ht[slot].jid, 0xFFFFFFFEu);
            return;
        }
    }
}

__device__ __forceinline__ uint32_t lookup_inline_callee(
    const FuncJob* __restrict__ d_jobs,
    const InlineSymSlot* __restrict__ d_ht,
    uint32_t ht_mask,
    uint32_t tu_id,
    uint32_t sym_id)
{
    uint32_t h = ((tu_id * 2654435761u) ^ (sym_id * 2246822519u)) & ht_mask;
    for (uint32_t p = 0; p <= ht_mask; p++) {
        uint32_t slot = (h + p) & ht_mask;
        uint32_t jid = d_ht[slot].jid;
        if (jid == 0xFFFFFFFFu) return 0xFFFFFFFFu;
        if (jid != 0xFFFFFFFEu && d_jobs[jid].tu_id == tu_id && d_jobs[jid].sym_id == sym_id)
            return jid;
    }
    return 0xFFFFFFFFu;
}

__global__ void k_arch_d_inline(
    const FuncJob* __restrict__ d_jobs,
    uint32_t num_jobs,
    const InlineSymSlot* __restrict__ d_ht,
    uint32_t ht_mask,
    IrOp* __restrict__ d_ir_arena,
    const IrFuncMeta* __restrict__ d_meta_snap,
    IrFuncMeta* __restrict__ d_meta,
    uint32_t* __restrict__ d_ir_bump,
    uint32_t ir_arena_cap,
    uint32_t* __restrict__ d_old_to_new,
    uint8_t* __restrict__ d_inlined_flag)
{
    uint32_t jid = blockIdx.x * blockDim.x + threadIdx.x;
    if (jid >= num_jobs) return;

    const IrFuncMeta pm = d_meta_snap[jid];
    const uint32_t n = pm.ir_len;
    if (n < 5u || n > 32768u || pm.ir_off + n > ir_arena_cap) return;
    const IrOp* pops = d_ir_arena + pm.ir_off;
    if (pops[0].op != IR_PUSH || (pops[0].r1 & 15u) != RBP ||
        pops[1].op != IR_MOV_RR64 || (pops[1].r1 & 15u) != RBP || (pops[1].r2 & 15u) != RSP ||
        pops[2].op != IR_PROLOGUE_SUB_RSP)
        return;

    const uint32_t my_tu = d_jobs[jid].tu_id;
    uint32_t cur_frame = (uint32_t)((pops[2].imm + 15ULL) & ~15ULL);
    // Wave 10A: Callees up to 700 ops for normal callers (<=8192 ops); compact helpers (<=128 ops) for huge callers
    const uint32_t max_len = (n <= 4096u) ? 8192u : (n + 2048u);
    const uint32_t max_callee_len = (n <= 4096u) ? 700u : 128u;

    // Pass 1: Estimate exact growth & count inlineable call sites
    // Non-nested inline sites in the same caller are never live simultaneously,
    // so they safely share a single callee scratch region of size max(cfsz + save_bytes)!
    uint32_t est_len = n;
    uint32_t max_add_stk = 0u;
    uint32_t inline_sites = 0u;
    for (uint32_t i = 3u; i < n; i++) {
        if (pops[i].op != IR_CALL_SYM) continue;
        uint32_t cjid = lookup_inline_callee(d_jobs, d_ht, ht_mask, my_tu, (uint32_t)pops[i].imm);
        if (cjid == 0xFFFFFFFFu || cjid == jid) continue;
        if (d_meta_snap[cjid].ir_len > max_callee_len) continue;
        uint32_t cfsz = 0u;
        if (!can_inline_callee(cjid, (uint32_t)pops[i].imm, d_ir_arena, d_meta_snap, cfsz)) continue;
        uint8_t cmask = d_meta_snap[cjid].used_callee_mask;
        uint32_t nsave = (uint32_t)__popc((unsigned)cmask);
        uint32_t save_bytes = ((nsave * 8u) + 15u) & ~15u;
        uint32_t body_ops = (d_meta_snap[cjid].ir_len - 5u) + nsave * 2u; // minus 3 prologue + 2 epilogue, plus saves/restores
        if (est_len + body_ops > max_len) continue;
        if (cfsz + save_bytes > 2048u) continue;
        est_len += body_ops;
        if (cfsz + save_bytes > max_add_stk) max_add_stk = cfsz + save_bytes;
        inline_sites++;
    }
    if (inline_sites == 0u) return;

    // Allocate fresh immutable output slice in d_ir_arena
    uint32_t new_off = atomicAdd(d_ir_bump, est_len + 4u);
    if (new_off + est_len + 4u > ir_arena_cap) return;
    IrOp* nops = d_ir_arena + new_off;

    static constexpr uint8_t CALLEE_GPRS[5] = {RBX, R12, R13, R14, R15};
    // Disjoint per-caller mapping slice in device scratch (only indices [0..n-1] written!)
    uint32_t* old_to_new = d_old_to_new + pm.ir_off;
    uint32_t c_old_to_new[704];
    uint32_t w = 0u;
    uint32_t cur_est = n;

    // Copy caller prologue (updated IR_PROLOGUE_SUB_RSP after loop)
    for (uint32_t i = 0u; i < 3u; i++) {
        old_to_new[i] = w;
        nops[w++] = pops[i];
    }

    for (uint32_t i = 3u; i < n; i++) {
        old_to_new[i] = w;
        const IrOp& po = pops[i];
        if (po.op == IR_CALL_SYM) {
            uint32_t cjid = lookup_inline_callee(d_jobs, d_ht, ht_mask, my_tu, (uint32_t)po.imm);
            uint32_t cfsz = 0u;
            if (cjid != 0xFFFFFFFFu && cjid != jid &&
                d_meta_snap[cjid].ir_len <= max_callee_len &&
                can_inline_callee(cjid, (uint32_t)po.imm, d_ir_arena, d_meta_snap, cfsz)) {
                const IrFuncMeta cm = d_meta_snap[cjid];
                uint8_t cmask = cm.used_callee_mask;
                uint32_t nsave = (uint32_t)__popc((unsigned)cmask);
                uint32_t save_bytes = ((nsave * 8u) + 15u) & ~15u;
                uint32_t body_ops = (cm.ir_len - 5u) + nsave * 2u;
                if (cur_est + body_ops <= max_len && cfsz + save_bytes <= 2048u) {
                    cur_est += body_ops;
                    int32_t rbp_delta = -(int32_t)cur_frame;
                    int32_t save_base = -(int32_t)(cur_frame + cfsz + 8u);

                    // Copy callee body (3 .. clen - 3) with leaf callee-saved register renaming!
                    // All caller-saved regs {R11, R10, R9, R8, RSI, RDI} are dead across IR_CALL_SYM,
                    // so renaming a leaf callee's RBX/R12..R15 into unused caller-saved regs eliminates
                    // stack save/restore spills inside hot loops completely!
                    const IrOp* cops = d_ir_arena + cm.ir_off;
                    const uint32_t clen = cm.ir_len;
                    uint8_t rmap[16];
                    for (int r = 0; r < 16; r++) rmap[r] = (uint8_t)r;
                    uint8_t spill_mask = cmask;
                    bool callee_is_leaf = true;
                    uint16_t c_used = 0u;
                    for (uint32_t c = 3u; c < clen - 2u; c++) {
                        uint8_t cop = cops[c].op;
                        if (cop == IR_CALL_SYM || cop == IR_CALL_R64) { callee_is_leaf = false; break; }
                        if (cop == IR_LEAVE || cop == IR_RET) continue;
                        c_used |= op_touched_gprs(cops[c]);
                    }
                    if (cmask != 0u && callee_is_leaf) {
                        static constexpr uint8_t FREE_POOL[4] = {R9, R8, RSI, RDI};
                        for (int r = 0; r < 5; r++) {
                            if ((cmask & (1u << r)) == 0u) continue;
                            for (int p = 0; p < 4; p++) {
                                uint8_t cand = FREE_POOL[p];
                                if ((c_used & (1u << cand)) == 0u) {
                                    rmap[CALLEE_GPRS[r]] = cand;
                                    c_used |= (uint16_t)(1u << cand);
                                    spill_mask &= (uint8_t)~(1u << r);
                                    break;
                                }
                            }
                        }
                    }
                    bool did_remap = (spill_mask != cmask);

                    // Strip caller-side RSP 16-byte alignment wrapper around inlined leaf callee
                    // (scheduler may interleave arg setup between mov r11,rsp / sub rsp,16 / and rsp,-16 / mov [rsp],r11!)
                    bool strip_post_rsp_restore = false;
                    if (callee_is_leaf && (c_used & (1u << RSP)) == 0u &&
                        i + 1u < n && (pops[i + 1u].flags & 1u) == 0u &&
                        pops[i + 1u].op == IR_MOV_RM64 && (pops[i + 1u].r1 & 15u) == RSP &&
                        (pops[i + 1u].r2 & 15u) == RSP && pops[i + 1u].imm == 0ULL) {
                        int32_t idx_mr = -1, idx_and = -1, idx_sub = -1, idx_mov = -1;
                        int32_t scan_lo = (w > 24u) ? (int32_t)(w - 24u) : 3;
                        bool wrap_ok = true;
                        for (int32_t k = (int32_t)w - 1; k >= scan_lo; k--) {
                            const IrOp& wo = nops[k];
                            uint8_t wop = wo.op;
                            if (wop == IR_NOP) continue;
                            if (wop == IR_JMP || wop == IR_JCC || wop == IR_CALL_SYM || wop == IR_CALL_R64 ||
                                wop == IR_PUSH || wop == IR_POP || wop == IR_LEAVE || wop == IR_RET ||
                                wop == IR_INLINE_ASM || wop == IR_RAW_BYTES) {
                                wrap_ok = false; break;
                            }
                            if (idx_mr < 0 && wop == IR_MOV_MR64 && (wo.r1 & 15u) == RSP &&
                                (wo.r2 & 15u) == R11 && wo.imm == 0ULL) {
                                idx_mr = k;
                                if (wo.flags & 1u) { wrap_ok = false; break; }
                                continue;
                            }
                            if (idx_mr >= 0 && idx_and < 0 && wop == IR_AND_RI64 &&
                                (wo.r1 & 15u) == RSP && wo.imm == 0xFFFFFFFFFFFFFFF0ULL) {
                                idx_and = k;
                                if (wo.flags & 1u) { wrap_ok = false; break; }
                                continue;
                            }
                            if (idx_and >= 0 && idx_sub < 0 && wop == IR_SUB_RI64 &&
                                (wo.r1 & 15u) == RSP && wo.imm == 16ULL) {
                                idx_sub = k;
                                if (wo.flags & 1u) { wrap_ok = false; break; }
                                continue;
                            }
                            if (idx_sub >= 0 && idx_mov < 0 && wop == IR_MOV_RR64 &&
                                (wo.r1 & 15u) == R11 && (wo.r2 & 15u) == RSP) {
                                idx_mov = k; break;
                            }
                            if (wo.flags & 1u) { wrap_ok = false; break; }
                            if ((op_touched_gprs(wo) & (1u << RSP)) != 0u) { wrap_ok = false; break; }
                            if (idx_mr >= 0 && (op_touched_gprs(wo) & (1u << R11)) != 0u) { wrap_ok = false; break; }
                        }
                        if (wrap_ok && idx_mov >= 0 && idx_sub > idx_mov && idx_and > idx_sub && idx_mr > idx_and) {
                            nops[idx_mov].op = IR_NOP;
                            nops[idx_sub].op = IR_NOP;
                            nops[idx_and].op = IR_NOP;
                            nops[idx_mr].op  = IR_NOP;
                            strip_post_rsp_restore = true;
                        }
                    }

                    // Save only remaining un-renamed callee-saved registers
                    int sidx = 0;
                    for (int r = 0; r < 5; r++) {
                        if (spill_mask & (1u << r)) {
                            nops[w++] = {IR_MOV_MR64, RBP, CALLEE_GPRS[r], 0, 0,
                                         (uint64_t)(int64_t)(save_base - sidx * 8)};
                            sidx++;
                        }
                    }

                    uint32_t body_w_start = w;
                    for (uint32_t c = 3u; c < clen - 2u; c++) {
                        c_old_to_new[c] = w;
                        IrOp co = cops[c];
                        if (co.op == IR_LEAVE && c + 1u < clen && cops[c + 1u].op == IR_RET) {
                            // Early return -> jump to l_after_body (patched below)
                            nops[w++] = {IR_JMP, 0, 0, 0, 0, (uint64_t)(clen - 2u)};
                            c_old_to_new[c + 1u] = w;
                            c++; // skip IR_RET
                            continue;
                        }
                        if (did_remap) remap_ir_op_gprs(co, rmap);
                        if (is_rbp_mem_load_or_lea(co.op) && (co.r2 & 15u) == RBP) {
                            int32_t d = (int32_t)(int64_t)co.imm + rbp_delta;
                            co.imm = (uint64_t)(int64_t)d;
                        } else if (is_rbp_mem_store(co.op) && (co.r1 & 15u) == RBP) {
                            int32_t d = (int32_t)(int64_t)co.imm + rbp_delta;
                            co.imm = (uint64_t)(int64_t)d;
                        }
                        nops[w++] = co;
                    }
                    uint32_t l_after_body = w;
                    c_old_to_new[clen - 2u] = l_after_body;
                    c_old_to_new[clen - 1u] = l_after_body;

                    // Patch internal callee branches & early-return jumps
                    for (uint32_t pw = body_w_start; pw < l_after_body; pw++) {
                        if (nops[pw].op == IR_JMP || nops[pw].op == IR_JCC) {
                            uint32_t ct = (uint32_t)nops[pw].imm;
                            if (ct >= 3u && ct <= clen - 1u)
                                nops[pw].imm = (uint64_t)c_old_to_new[ct];
                        }
                    }

                    // Restore only remaining un-renamed callee-saved registers
                    sidx = 0;
                    for (int r = 0; r < 5; r++) {
                        if (spill_mask & (1u << r)) {
                            nops[w++] = {IR_MOV_RM64, CALLEE_GPRS[r], RBP, 0, 0,
                                         (uint64_t)(int64_t)(save_base - sidx * 8)};
                            sidx++;
                        }
                    }
                    if (strip_post_rsp_restore) {
                        i++;
                        old_to_new[i] = w;
                    }
                    continue;
                }
            }
        }
        nops[w++] = po;
    }
    uint32_t end_w = w;

    // Update caller's IR_PROLOGUE_SUB_RSP with added stack bytes
    nops[2].imm = (uint64_t)(cur_frame + max_add_stk);

    // Patch caller's original IR_JMP / IR_JCC / switch-JT targets
    for (uint32_t i = 3u; i < n; i++) {
        uint8_t op = pops[i].op;
        if (is_branch_target_op(op)) {
            uint32_t nw = old_to_new[i];
            uint32_t ot = (uint32_t)pops[i].imm;
            if (ot <= n) nops[nw].imm = (uint64_t)((ot == n) ? end_w : old_to_new[ot]);
        }
    }

    d_meta[jid].ir_off = new_off;
    d_meta[jid].ir_len = w;
    if (d_inlined_flag) d_inlined_flag[jid] = 1u;
}

__global__ void k_arch_d_opt_o3(
    const FuncJob* __restrict__ d_jobs,
    const uint32_t* __restrict__ d_sorted_job_idx,
    uint32_t num_jobs,
    IrOp* __restrict__ d_ir_arena,
    IrFuncMeta* __restrict__ d_meta,
    uint32_t* __restrict__ d_ir_bump,
    uint32_t ir_arena_cap,
    uint32_t opt_level,
    const uint8_t* __restrict__ d_filter_flag,
    uint32_t* __restrict__ d_o2n)
{
    uint32_t idx = blockIdx.x * blockDim.x + threadIdx.x;
    uint32_t stride = gridDim.x * blockDim.x;
    for (uint32_t slot = idx; slot < num_jobs; slot += stride) {
        uint32_t jid = d_sorted_job_idx ? d_sorted_job_idx[slot] : slot;
        if (d_filter_flag && d_filter_flag[jid] == 0u) continue;
        opt_o3_single_func(jid, d_ir_arena, d_meta, d_ir_bump, ir_arena_cap, opt_level, d_o2n);
    }
}

void gpu_launch_opt_o3(
    uint32_t warp_blocks,
    const FuncJob* d_jobs,
    const uint32_t* d_sorted_job_idx,
    const TuEnv* d_envs,
    uint32_t num_jobs,
    IrOp* d_ir_arena,
    IrFuncMeta* d_meta,
    uint32_t* d_ir_bump,
    uint32_t ir_arena_cap,
    uint32_t compile_flags)
{
    uint32_t opt_level = (compile_flags & CF_OPT_MASK) >> CF_OPT_SHIFT;
    if (opt_level == 0u || num_jobs == 0u) return;

    static IrFuncMeta*    s_meta_snap = nullptr;
    static uint32_t       s_snap_cap  = 0u;
    static InlineSymSlot* s_ht        = nullptr;
    static uint32_t       s_ht_cap    = 0u;
    static uint8_t*       s_inl_flag  = nullptr;
    static uint32_t       s_flag_cap  = 0u;
    static uint32_t*      s_o2n       = nullptr;
    static uint32_t       s_o2n_cap   = 0u;
    uint32_t ht_mask = 0u;
    if (ir_arena_cap > s_o2n_cap) {
        if (s_o2n) cudaFree(s_o2n);
        s_o2n_cap = ir_arena_cap;
        cudaMalloc(&s_o2n, (size_t)s_o2n_cap * sizeof(uint32_t));
    }

    // Stage -1 (-O2+): Constant-size memcpy/memset/rep-movsb intrinsic lowering + pre-inline cleanup
    if (opt_level >= 2u && d_envs != nullptr) {
        uint32_t mem_blocks = (num_jobs + 63u) / 64u;
        k_arch_d_lower_mem_intrinsics<<<mem_blocks, 64>>>(
            d_jobs, d_envs, num_jobs, d_ir_arena, d_meta, d_ir_bump, ir_arena_cap, s_o2n);
        k_arch_d_cleanup_ir<<<mem_blocks, 64>>>(num_jobs, d_ir_arena, d_meta, s_o2n);
    }

    // Stage 0 (-O2+): 3-round GPU-parallel IR function inlining + post-round cleanup
    if (opt_level >= 2u && num_jobs > 1u) {
        if (num_jobs > s_snap_cap) {
            if (s_meta_snap) cudaFree(s_meta_snap);
            s_snap_cap = num_jobs < 1024u ? 1024u : num_jobs * 2u;
            cudaMalloc(&s_meta_snap, s_snap_cap * sizeof(IrFuncMeta));
        }
        if (ir_arena_cap > s_o2n_cap) {
            if (s_o2n) cudaFree(s_o2n);
            s_o2n_cap = ir_arena_cap;
            cudaMalloc(&s_o2n, (size_t)s_o2n_cap * sizeof(uint32_t));
        }
        uint32_t need_ht = 256u;
        while (need_ht < num_jobs * 2u) need_ht <<= 1;
        if (need_ht > s_ht_cap) {
            if (s_ht) cudaFree(s_ht);
            s_ht_cap = need_ht;
            cudaMalloc(&s_ht, s_ht_cap * sizeof(InlineSymSlot));
        }
        ht_mask = need_ht - 1u;
        cudaMemsetAsync(s_ht, 0xFF, need_ht * sizeof(InlineSymSlot));
        uint32_t map_blocks = (num_jobs + 127u) / 128u;
        k_build_inline_map<<<map_blocks, 128>>>(d_jobs, num_jobs, s_ht, ht_mask);

        uint32_t inl_blocks = (num_jobs + 63u) / 64u;
        for (int round = 0; round < 3; round++) {
            cudaMemcpyAsync(s_meta_snap, d_meta, num_jobs * sizeof(IrFuncMeta), cudaMemcpyDeviceToDevice);
            k_arch_d_inline<<<inl_blocks, 64>>>(
                d_jobs, num_jobs, s_ht, ht_mask, d_ir_arena, s_meta_snap, d_meta, d_ir_bump, ir_arena_cap, s_o2n, nullptr);
            k_arch_d_cleanup_ir<<<inl_blocks, 64>>>(num_jobs, d_ir_arena, d_meta, s_o2n);
        }
        // Wave 10C: Re-lower constant-size memcpy/memset exposed by Stage 0 wrapper inlining!
        if (d_envs != nullptr) {
            k_arch_d_lower_mem_intrinsics<<<inl_blocks, 64>>>(
                d_jobs, d_envs, num_jobs, d_ir_arena, d_meta, d_ir_bump, ir_arena_cap, s_o2n);
            k_arch_d_cleanup_ir<<<inl_blocks, 64>>>(num_jobs, d_ir_arena, d_meta, s_o2n);
        }
    }

    if (ir_arena_cap > s_o2n_cap) {
        if (s_o2n) cudaFree(s_o2n);
        s_o2n_cap = ir_arena_cap;
        cudaMalloc(&s_o2n, (size_t)s_o2n_cap * sizeof(uint32_t));
    }
    uint32_t blocks = (num_jobs + 127u) / 128u;
    if (blocks > warp_blocks) blocks = warp_blocks;
    if (blocks == 0u) blocks = 1u;
    k_arch_d_opt_o3<<<blocks, 128>>>(
        d_jobs, d_sorted_job_idx, num_jobs, d_ir_arena, d_meta,
        d_ir_bump, ir_arena_cap, opt_level, nullptr, s_o2n);

    // Stage 6 (-O2+): Post-O3 cleanup pass
    if (opt_level >= 2u) {
        uint32_t post_blocks = (num_jobs + 63u) / 64u;
        k_arch_d_cleanup_ir<<<post_blocks, 64>>>(num_jobs, d_ir_arena, d_meta, s_o2n, !(opt_level >= 3u && num_jobs > 1u));
    }

    // Stage 7 (-O3): Post-O3 Inlining + Selective Re-O3!
    // After Pass 1 shrinks callees (e.g. ZSTD_hashPtr 400->128 ops, frame 0x750->0x20)
    // and shrinks large callers (e.g. doubleFast >2560->1171 ops), hot helpers now fit cleanly!
    if (opt_level >= 3u && num_jobs > 1u) {
        if (num_jobs > s_flag_cap) {
            if (s_inl_flag) cudaFree(s_inl_flag);
            s_flag_cap = num_jobs < 1024u ? 1024u : num_jobs * 2u;
            cudaMalloc(&s_inl_flag, s_flag_cap * sizeof(uint8_t));
        }
        cudaMemsetAsync(s_inl_flag, 0, num_jobs * sizeof(uint8_t));
        uint32_t inl_blocks = (num_jobs + 63u) / 64u;
        cudaMemcpyAsync(s_meta_snap, d_meta, num_jobs * sizeof(IrFuncMeta), cudaMemcpyDeviceToDevice);
        k_arch_d_inline<<<inl_blocks, 64>>>(
            d_jobs, num_jobs, s_ht, ht_mask, d_ir_arena, s_meta_snap, d_meta, d_ir_bump, ir_arena_cap, s_o2n, s_inl_flag);
        k_arch_d_cleanup_ir<<<inl_blocks, 64>>>(num_jobs, d_ir_arena, d_meta, s_o2n);
        if (d_envs != nullptr) {
            k_arch_d_lower_mem_intrinsics<<<inl_blocks, 64>>>(
                d_jobs, d_envs, num_jobs, d_ir_arena, d_meta, d_ir_bump, ir_arena_cap, s_o2n);
            k_arch_d_cleanup_ir<<<inl_blocks, 64>>>(num_jobs, d_ir_arena, d_meta, s_o2n);
        }
        k_arch_d_opt_o3<<<blocks, 128>>>(
            d_jobs, d_sorted_job_idx, num_jobs, d_ir_arena, d_meta,
            d_ir_bump, ir_arena_cap, opt_level, s_inl_flag, s_o2n);
        cudaMemsetAsync(s_inl_flag, 0, num_jobs * sizeof(uint8_t));
        k_arch_d_cleanup_ir<<<inl_blocks, 64>>>(num_jobs, d_ir_arena, d_meta, s_o2n, true, s_inl_flag);
        // Wave 16: Selective post-push/pop-lowering Pass B + DCE + frame compaction (no Pass A / loop re-unroll!)
        k_arch_d_cleanup_ir<<<inl_blocks, 64>>>(num_jobs, d_ir_arena, d_meta, s_o2n, false, nullptr, s_inl_flag);
    }
}
