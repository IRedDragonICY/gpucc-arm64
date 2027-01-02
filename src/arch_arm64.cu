#include "common.cuh"
#include "gpu_x86_enc.cuh"
#include "gpu_types.cuh"
#define GPU_IR_NO_X86_KERNELS
#include "gpu_ir.cuh"
#undef GPU_IR_NO_X86_KERNELS
#include "gpu_arm64_enc.cuh"

// ============================================================
// Kernel D3-ARM64: 32-Lane Warp-Cooperative AArch64 Lowering!
// Translates gpucc Arch-D IrOp stream directly into native AAPCS64 machine code.
// ============================================================

__device__ __noinline__ bool emit_a64_logic_imm(
    Arm64Asm& a, uint32_t opc_base32, bool sf, uint8_t rd, uint8_t rn, uint64_t imm)
{
    if (rn == A64_SP) return false; // Rn=31 encodes XZR in AArch64 logical-immediate
    uint32_t W = sf ? 64u : 32u;
    uint64_t mask = sf ? ~0ULL : 0xFFFFFFFFULL;
    uint64_t v = imm & mask;
    if (v == 0ULL || v == mask) return false;
    uint32_t immr = 0u, imms = 0u;
    uint32_t tz = (uint32_t)(__ffsll((long long)v) - 1);
    uint64_t w = v >> tz;
    if ((w & (w + 1ULL)) == 0ULL) {
        uint32_t ones = (uint32_t)__popcll(w);
        immr = (W - tz) & (W - 1u);
        imms = ones - 1u;
    } else {
        uint64_t nv = (~v) & mask;
        uint32_t tz0 = (uint32_t)(__ffsll((long long)nv) - 1);
        uint64_t w0 = nv >> tz0;
        if ((w0 & (w0 + 1ULL)) != 0ULL) return false;
        uint32_t zeros = (uint32_t)__popcll(w0);
        uint32_t ones = W - zeros;
        uint32_t rot_left = (tz0 + zeros) & (W - 1u);
        immr = (W - rot_left) & (W - 1u);
        imms = ones - 1u;
    }
    uint32_t N = sf ? 1u : 0u;
    uint32_t sf_bit = sf ? 0x80000000u : 0u;
    a.emit32(sf_bit | opc_base32 | (N << 22) | (immr << 16) | (imms << 10) |
             ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    return true;
}

struct A64ExtRegs {
    int32_t  disp[12];
    uint8_t  kind[12];     // 1=i64, 2=i32s, 3=u32, 5=u8, 6=i8, 8=u16, 9=i16, 11..14=mixed
    uint8_t  a64_reg[12];  // X12..X15, X30, X6..X7 (leaf only), X24..X28 (callee-saved)
    int      n;
    int      n_cs;         // count of regs >= 24
    int32_t  ext_save_base; // -(orig_fsz + 8)
    uint32_t extra_fsz;     // ((n_cs * 8 + 15) & ~15)

    __device__ __forceinline__ int find(int32_t d) const {
        for (int k = 0; k < n; k++) {
            if (disp[k] == d) return k;
        }
        return -1;
    }
};

struct A64ExtScratch {
    int32_t  ht_disp[512];
    uint32_t ht_state[512];    // [31:24]=kind, [23:0]=weighted_uses
    int32_t  ht_lea_span[512]; // deduplicated max LEA span per slot
    uint32_t ht_first[512];    // min IR op index accessing slot (for non-leaf call-free x12..x15!)
    uint32_t ht_last[512];     // max IR op index accessing slot
    int32_t  lea_disp[256];
    int32_t  lea_span[256];
    uint32_t loop_bits[64];      // 64*32 = 2048 buckets * 32 ops = 65536 ops
    uint32_t call_bits[64];      // buckets containing a raw CALL (IR_CALL_SYM / IR_CALL_R64)
    uint32_t loop_call_bits[64]; // buckets enclosed by a backward-branch loop containing a CALL
    uint32_t n_leas;
    uint32_t lea_ovf;
};

__device__ __noinline__ bool a64_reg_dead_next(
    uint32_t next_i, uint32_t lim, const IrOp* ops, uint8_t reg);

__device__ __noinline__ bool a64_is_32bit_only_consumer(
    uint32_t start_i, uint32_t lim, const IrOp* ops, uint8_t reg)
{
    uint32_t j = start_i;
    int skipped = 0;
    while (j < lim && skipped < 4) {
        if ((ops[j].flags & 1u) != 0u) return false;
        uint8_t sop = ops[j].op;
        if (sop == IR_NOP) { j++; continue; }
        // Wave 31: Skip up to 4 independent register/load setup ops that do not touch `reg`
        bool ind = (sop == IR_MOV_RI32 || sop == IR_MOV_RI64 || sop == IR_LEA_RIP_RELOC ||
                    sop == IR_MOV_RIP_GOT || sop == IR_MOV_SYM_32S) && ((ops[j].r1 & 15u) != reg);
        if (!ind && (sop == IR_MOV_RR32 || sop == IR_MOV_RR64 || sop == IR_LEA ||
                     sop == IR_MOV_RM64 || sop == IR_MOV_RM32 || sop == IR_MOVSXD_RM ||
                     sop == IR_MOVZX_RM8 || sop == IR_MOVSX_RM8 || sop == IR_MOVZX_RM16 || sop == IR_MOVSX_RM16 ||
                     sop == IR_MOVSXD_RR || sop == IR_MOVSX_RR8 || sop == IR_MOVZX_RR8 ||
                     sop == IR_MOVSX_RR16 || sop == IR_MOVZX_RR16)) {
            ind = ((ops[j].r1 & 15u) != reg && (ops[j].r2 & 15u) != reg);
        }
        if (ind) { j++; skipped++; continue; }
        break;
    }
    if (j >= lim || (ops[j].flags & 1u) != 0u) return false;
    const IrOp& nxt = ops[j];
    uint8_t op = nxt.op;
    bool r1 = ((nxt.r1 & 15u) == reg);
    bool r2 = ((nxt.r2 & 15u) == reg);
    switch (op) {
        case IR_MOV_RR32:
            if (!r2) return false;
            return r1 || a64_reg_dead_next(j + 1u, lim, ops, reg);
        case IR_MOV_MR32:
            if (!r2 || r1) return false; // r1 is 64-bit base pointer!
            return a64_reg_dead_next(j + 1u, lim, ops, reg);
        case IR_ADD_RR32: case IR_SUB_RR32: case IR_AND_RR32:
        case IR_OR_RR32:  case IR_XOR_RR32: case IR_IMUL_RR32:
            if (!r1 && !r2) return false;
            return r1 || a64_reg_dead_next(j + 1u, lim, ops, reg);
        case IR_ADD_RI32: case IR_SUB_RI32: case IR_AND_RI32:
        case IR_OR_RI32:  case IR_XOR_RI32: case IR_NEG32: case IR_NOT32:
            return r1;
        case IR_CMP_RR32: case IR_TEST_RR32:
            if (!r1 && !r2) return false;
            return a64_reg_dead_next(j + 1u, lim, ops, reg);
        case IR_CMP_RI32:
            if (!r1) return false;
            return a64_reg_dead_next(j + 1u, lim, ops, reg);
        default:
            return false;
    }
}

__device__ __noinline__ void emit_one_ir_op_arm64(
    uint32_t ir_idx, const IrOp* ops, uint32_t ir_cnt, const IrFuncMeta& fm, Arm64Asm& a,
    uint32_t sp_fsz = 0u, const A64ExtRegs* ext = nullptr)
{
    const IrOp& o = ops[ir_idx];
    static const uint8_t CALLEE_A64[5] = {19, 20, 21, 22, 23}; // RBX, R12..R15
    const uint8_t d = x64_to_a64_reg(o.r1);
    const uint8_t s = x64_to_a64_reg(o.r2);
    const int32_t disp = (int32_t)(int64_t)o.imm;
    auto fix_fp_base = [&](uint8_t base, int32_t off, uint8_t& out_base, int32_t& out_off) {
        if (sp_fsz > 0u && base == A64_FP && off < -256) {
            int32_t soff = (int32_t)sp_fsz + off;
            if (soff >= 0) { out_base = A64_SP; out_off = soff; return; }
        }
        out_base = base;
        out_off  = off;
    };

    switch (o.op) {
        case IR_NOP:
        case IR_ASM_BARRIER:
        case IR_INLINE_ASM:
        case IR_CLABEL:
        case IR_CQO:
        case IR_CDQ:
            break;

        case IR_RAW_BYTES:
            a.nop();
            break;

        case IR_UD2:
            a.brk(0);
            break;

        case IR_RET:
            // AAPCS64 returns integer values in X0; MIR holds return value in RAX (X9)
            a.mov_rr(true, A64_X0, A64_X9);
            a.ret(A64_LR);
            break;

        case IR_LEAVE:
            if (fm.used_callee_mask) {
                uint8_t cregs[5];
                int32_t coffs[5];
                int cnt = 0;
                for (int r = 0; r < 5; r++) {
                    if (fm.used_callee_mask & (1u << r)) {
                        cregs[cnt] = CALLEE_A64[r];
                        coffs[cnt] = fm.callee_save_base - cnt * 8;
                        cnt++;
                    }
                }
                for (int k = 0; k < cnt; ) {
                    uint8_t mb0; int32_t mo0; fix_fp_base(A64_FP, coffs[k], mb0, mo0);
                    if (k + 1 < cnt) {
                        uint8_t mb1; int32_t mo1; fix_fp_base(A64_FP, coffs[k + 1], mb1, mo1);
                        if (mb1 == mb0 && mo0 == mo1 + 8 && (mo1 & 7) == 0 && mo1 >= -512 && mo1 <= 504) {
                            a.ldp64(cregs[k + 1], cregs[k], mb1, mo1);
                            k += 2;
                            continue;
                        }
                    }
                    a.ldr64(cregs[k], mb0, mo0);
                    k++;
                }
            }
            if (ext && ext->n_cs > 0) {
                uint8_t eregs[5];
                int32_t eoffs[5];
                int ecnt = 0;
                for (int j = 0; j < ext->n; j++) {
                    if (ext->a64_reg[j] >= 24u && ext->a64_reg[j] <= 28u) {
                        eregs[ecnt] = ext->a64_reg[j];
                        eoffs[ecnt] = ext->ext_save_base - ecnt * 8;
                        ecnt++;
                    }
                }
                for (int k = 0; k < ecnt; ) {
                    uint8_t mb0; int32_t mo0; fix_fp_base(A64_FP, eoffs[k], mb0, mo0);
                    if (k + 1 < ecnt) {
                        uint8_t mb1; int32_t mo1; fix_fp_base(A64_FP, eoffs[k + 1], mb1, mo1);
                        if (mb1 == mb0 && mo0 == mo1 + 8 && (mo1 & 7) == 0 && mo1 >= -512 && mo1 <= 504) {
                            a.ldp64(eregs[k + 1], eregs[k], mb1, mo1);
                            k += 2;
                            continue;
                        }
                    }
                    a.ldr64(eregs[k], mb0, mo0);
                    k++;
                }
            }
            a.mov_rr(true, A64_SP, A64_FP);
            a.ldp_post(A64_FP, A64_LR, A64_SP, 16);
            break;

        case IR_PROLOGUE_SUB_RSP: {
            uint32_t orig_fsz = (uint32_t)((o.imm + 15ULL) & ~15ULL);
            uint32_t fsz = orig_fsz + (ext ? ext->extra_fsz : 0u);
            if (fsz != 0) {
                a.add_any_imm(true, A64_SP, A64_SP, -(int32_t)fsz);
            }
            if (fm.used_callee_mask) {
                uint8_t cregs[5];
                int32_t coffs[5];
                int cnt = 0;
                for (int r = 0; r < 5; r++) {
                    if (fm.used_callee_mask & (1u << r)) {
                        cregs[cnt] = CALLEE_A64[r];
                        coffs[cnt] = fm.callee_save_base - cnt * 8;
                        cnt++;
                    }
                }
                for (int k = 0; k < cnt; ) {
                    uint8_t mb0; int32_t mo0; fix_fp_base(A64_FP, coffs[k], mb0, mo0);
                    if (k + 1 < cnt) {
                        uint8_t mb1; int32_t mo1; fix_fp_base(A64_FP, coffs[k + 1], mb1, mo1);
                        if (mb1 == mb0 && mo0 == mo1 + 8 && (mo1 & 7) == 0 && mo1 >= -512 && mo1 <= 504) {
                            a.stp64(cregs[k + 1], cregs[k], mb1, mo1);
                            k += 2;
                            continue;
                        }
                    }
                    a.str64(cregs[k], mb0, mo0);
                    k++;
                }
            }
            if (ext && ext->n_cs > 0) {
                uint8_t eregs[5];
                int32_t eoffs[5];
                int ecnt = 0;
                for (int j = 0; j < ext->n; j++) {
                    if (ext->a64_reg[j] >= 24u && ext->a64_reg[j] <= 28u) {
                        eregs[ecnt] = ext->a64_reg[j];
                        eoffs[ecnt] = ext->ext_save_base - ecnt * 8;
                        ecnt++;
                    }
                }
                for (int k = 0; k < ecnt; ) {
                    uint8_t mb0; int32_t mo0; fix_fp_base(A64_FP, eoffs[k], mb0, mo0);
                    if (k + 1 < ecnt) {
                        uint8_t mb1; int32_t mo1; fix_fp_base(A64_FP, eoffs[k + 1], mb1, mo1);
                        if (mb1 == mb0 && mo0 == mo1 + 8 && (mo1 & 7) == 0 && mo1 >= -512 && mo1 <= 504) {
                            a.stp64(eregs[k + 1], eregs[k], mb1, mo1);
                            k += 2;
                            continue;
                        }
                    }
                    a.str64(eregs[k], mb0, mo0);
                    k++;
                }
            }
            break;
        }

        case IR_PUSH:
            if (ir_idx == 0u && o.r1 == RBP) {
                a.stp_pre(A64_FP, A64_LR, A64_SP, -16);
            } else {
                a.str_pre64(d, A64_SP, -16);
            }
            break;

        case IR_POP:
            a.ldr_post64(d, A64_SP, 16);
            break;

        case IR_MOV_RR64: a.mov_rr(true, d, s); break;
        case IR_MOV_RR32: a.mov_rr(false, d, s); break;
        case IR_MOV_RI64: a.mov_imm64(d, o.imm); break;
        case IR_MOV_RI32: a.mov_imm32(d, (uint32_t)o.imm); break;

        case IR_MOV_RM64:
            if (s == A64_FP && disp >= 16) {
                // AAPCS64 callee parameter ABI: arg 6 -> x6, arg 7 -> x7, arg 8+ -> [x29, #16+]
                if (disp == 16)      a.mov_rr(true, d, 6);
                else if (disp == 24) a.mov_rr(true, d, 7);
                else                 a.ldr64(d, A64_FP, disp - 16);
            } else if (ext && ext->n > 0 && s == A64_FP && disp < 0 && (o.flags & 0x30u) == 0u) {
                int ei = ext->find(disp);
                if (ei >= 0) { a.mov_rr(true, d, ext->a64_reg[ei]); break; }
                if (d == A64_SP) {
                    uint8_t mb; int32_t mo; fix_fp_base(s, disp, mb, mo);
                    a.ldr64(A64_IP0, mb, mo); a.mov_rr(true, A64_SP, A64_IP0);
                } else {
                    uint8_t mb; int32_t mo; fix_fp_base(s, disp, mb, mo);
                    a.ldr64(d, mb, mo);
                }
            } else if (d == A64_SP) {
                uint8_t mb; int32_t mo; fix_fp_base(s, disp, mb, mo);
                a.ldr64(A64_IP0, mb, mo); a.mov_rr(true, A64_SP, A64_IP0);
            } else {
                uint8_t mb; int32_t mo; fix_fp_base(s, disp, mb, mo);
                a.ldr64(d, mb, mo);
            }
            break;
        case IR_MOV_RM32: {
            if (ext && ext->n > 0 && s == A64_FP && disp < 0 && (o.flags & 0x30u) == 0u) {
                int ei = ext->find(disp);
                if (ei >= 0) { a.mov_rr(false, d, ext->a64_reg[ei]); break; }
            }
            uint8_t mb; int32_t mo; fix_fp_base(s, disp, mb, mo); a.ldr32(d, mb, mo);
            break;
        }
        case IR_MOVSXD_RM: {
            if (ext && ext->n > 0 && s == A64_FP && disp < 0 && (o.flags & 0x30u) == 0u) {
                int ei = ext->find(disp);
                if (ei >= 0) {
                    if (ext->kind[ei] == 11u || ext->kind[ei] == 12u) {
                        if (a64_is_32bit_only_consumer(ir_idx + 1u, ir_cnt, ops, o.r1 & 15u))
                            a.mov_rr(false, d, ext->a64_reg[ei]);
                        else
                            a.sxtw64(d, ext->a64_reg[ei]);
                    } else {
                        a.mov_rr(true, d, ext->a64_reg[ei]);
                    }
                    break;
                }
            }
            uint8_t mb; int32_t mo; fix_fp_base(s, disp, mb, mo); a.ldrsw(d, mb, mo);
            break;
        }
        case IR_MOVSX_RM8: {
            if (ext && ext->n > 0 && s == A64_FP && disp < 0 && (o.flags & 0x30u) == 0u) {
                int ei = ext->find(disp);
                if (ei >= 0) {
                    if (ext->kind[ei] == 11u || ext->kind[ei] == 13u) a.sxtb64(d, ext->a64_reg[ei]);
                    else                                              a.mov_rr(true, d, ext->a64_reg[ei]);
                    break;
                }
            }
            uint8_t mb; int32_t mo; fix_fp_base(s, disp, mb, mo); a.ldrsb64(d, mb, mo);
            break;
        }
        case IR_MOVZX_RM8: {
            if (ext && ext->n > 0 && s == A64_FP && disp < 0 && (o.flags & 0x30u) == 0u) {
                int ei = ext->find(disp);
                if (ei >= 0) {
                    if (ext->kind[ei] == 11u) a.uxtb32(d, ext->a64_reg[ei]);
                    else                      a.mov_rr(false, d, ext->a64_reg[ei]);
                    break;
                }
            }
            uint8_t mb; int32_t mo; fix_fp_base(s, disp, mb, mo); a.ldrb(d, mb, mo);
            break;
        }
        case IR_MOVSX_RM16: {
            if (ext && ext->n > 0 && s == A64_FP && disp < 0 && (o.flags & 0x30u) == 0u) {
                int ei = ext->find(disp);
                if (ei >= 0) {
                    if (ext->kind[ei] == 11u || ext->kind[ei] == 14u) a.sxth64(d, ext->a64_reg[ei]);
                    else                                              a.mov_rr(true, d, ext->a64_reg[ei]);
                    break;
                }
            }
            uint8_t mb; int32_t mo; fix_fp_base(s, disp, mb, mo); a.ldrsh64(d, mb, mo);
            break;
        }
        case IR_MOVZX_RM16: {
            if (ext && ext->n > 0 && s == A64_FP && disp < 0 && (o.flags & 0x30u) == 0u) {
                int ei = ext->find(disp);
                if (ei >= 0) {
                    if (ext->kind[ei] == 11u) a.uxth32(d, ext->a64_reg[ei]);
                    else                      a.mov_rr(false, d, ext->a64_reg[ei]);
                    break;
                }
            }
            uint8_t mb; int32_t mo; fix_fp_base(s, disp, mb, mo); a.ldrh(d, mb, mo);
            break;
        }

        case IR_MOV_MR64: {
            if (ext && ext->n > 0 && d == A64_FP && disp < 0 && (o.flags & 0x30u) == 0u) {
                int ei = ext->find(disp);
                if (ei >= 0) { a.mov_rr(true, ext->a64_reg[ei], s); break; }
            }
            uint8_t mb; int32_t mo; fix_fp_base(d, disp, mb, mo);
            if (s == A64_SP) { a.mov_rr(true, A64_IP0, A64_SP); a.str64(A64_IP0, mb, mo); }
            else { a.str64(s, mb, mo); }
            break;
        }
        case IR_MOV_MR32: {
            if (ext && ext->n > 0 && d == A64_FP && disp < 0 && (o.flags & 0x30u) == 0u) {
                int ei = ext->find(disp);
                if (ei >= 0) {
                    if (ext->kind[ei] == 11u)     a.bfi64_low32(ext->a64_reg[ei], s);
                    else if (ext->kind[ei] == 2u) a.sxtw64(ext->a64_reg[ei], s);
                    else                          a.mov_rr(false, ext->a64_reg[ei], s);
                    break;
                }
            }
            uint8_t mb; int32_t mo; fix_fp_base(d, disp, mb, mo); a.str32(s, mb, mo);
            break;
        }
        case IR_MOV_MR16: {
            if (ext && ext->n > 0 && d == A64_FP && disp < 0 && (o.flags & 0x30u) == 0u) {
                int ei = ext->find(disp);
                if (ei >= 0) {
                    if (ext->kind[ei] == 11u)     a.bfi64_low16(ext->a64_reg[ei], s);
                    else if (ext->kind[ei] == 9u) a.sxth64(ext->a64_reg[ei], s);
                    else                          a.uxth32(ext->a64_reg[ei], s);
                    break;
                }
            }
            uint8_t mb; int32_t mo; fix_fp_base(d, disp, mb, mo); a.strh(s, mb, mo);
            break;
        }
        case IR_MOV_MR8: {
            if (ext && ext->n > 0 && d == A64_FP && disp < 0 && (o.flags & 0x30u) == 0u) {
                int ei = ext->find(disp);
                if (ei >= 0) {
                    if (ext->kind[ei] == 11u)     a.bfi64_low8(ext->a64_reg[ei], s);
                    else if (ext->kind[ei] == 6u) a.sxtb64(ext->a64_reg[ei], s);
                    else                          a.uxtb32(ext->a64_reg[ei], s);
                    break;
                }
            }
            uint8_t mb; int32_t mo; fix_fp_base(d, disp, mb, mo); a.strb(s, mb, mo);
            break;
        }

        case IR_MOVSX_RR8:  a.sxtb64(d, s); break;
        case IR_MOVZX_RR8:  a.uxtb32(d, s); break;
        case IR_MOVSX_RR16: a.sxth64(d, s); break;
        case IR_MOVZX_RR16: a.uxth32(d, s); break;
        case IR_MOVSXD_RR:
            if (a64_is_32bit_only_consumer(ir_idx + 1u, ir_cnt, ops, o.r1 & 15u)) {
                if (d != s) a.mov_rr(false, d, s);
            } else {
                a.sxtw64(d, s);
            }
            break;

        case IR_LEA:           a.add_any_imm(true, d, s, disp); break;
        case IR_LEA_RIP_RELOC: a.adrp_add_reloc(d, (uint32_t)o.imm, (int32_t)o.aux, o.r2); break;
        case IR_MOV_RIP_GOT:   a.adrp_got_load(d, (uint32_t)o.imm); break;
        case IR_MOV_SYM_32S:   a.adrp_add_reloc(d, (uint32_t)o.imm, 0, REL_SYM); break;

        // ---- 64-bit ALU reg-reg ----
        case IR_ADD_RR64:
            if (d == A64_SP) {
                a.mov_rr(true, A64_IP0, A64_SP);
                a.add_rr(true, A64_IP0, A64_IP0, s);
                a.mov_rr(true, A64_SP, A64_IP0);
            } else if (s == A64_SP) {
                a.mov_rr(true, A64_IP0, A64_SP);
                a.add_rr(true, d, d, A64_IP0);
            } else if (ir_idx + 1 < ir_cnt && ops[ir_idx + 1].op == IR_SETCC &&
                       (ops[ir_idx + 1].r1 == CC_B || ops[ir_idx + 1].r1 == CC_O)) {
                a.adds_rr(true, d, d, s);
            } else {
                a.add_rr(true, d, d, s);
            }
            break;
        case IR_SUB_RR64:
            if (d == A64_SP) {
                // C99 VLA / alloca: subtract from SP via IP0 and enforce 16-byte SP alignment
                a.mov_rr(true, A64_IP0, A64_SP);
                a.sub_rr(true, A64_IP0, A64_IP0, s);
                a.mov_imm64(A64_IP1, ~15ULL);
                a.and_rr(true, A64_IP0, A64_IP0, A64_IP1);
                a.mov_rr(true, A64_SP, A64_IP0);
            } else if (s == A64_SP) {
                a.mov_rr(true, A64_IP0, A64_SP);
                a.sub_rr(true, d, d, A64_IP0);
            } else if (ir_idx + 1 < ir_cnt && ops[ir_idx + 1].op == IR_SETCC &&
                       (ops[ir_idx + 1].r1 == CC_B || ops[ir_idx + 1].r1 == CC_O)) {
                a.subs_rr(true, d, d, s);
            } else {
                a.sub_rr(true, d, d, s);
            }
            break;
        case IR_AND_RR64:  a.and_rr(true, d, d, s); break;
        case IR_OR_RR64:   a.orr_rr(true, d, d, s); break;
        case IR_XOR_RR64:  a.eor_rr(true, d, d, s); break;
        case IR_CMP_RR64:  a.subs_rr(true, A64_ZR, d, s); break;
        case IR_TEST_RR64: a.ands_rr(true, A64_ZR, d, s); break;

        // ---- 32-bit ALU reg-reg ----
        case IR_ADD_RR32:
            if (ir_idx + 1 < ir_cnt && ops[ir_idx + 1].op == IR_SETCC &&
                (ops[ir_idx + 1].r1 == CC_B || ops[ir_idx + 1].r1 == CC_O)) {
                a.adds_rr(false, d, d, s);
            } else {
                a.add_rr(false, d, d, s);
            }
            break;
        case IR_SUB_RR32:
            if (ir_idx + 1 < ir_cnt && ops[ir_idx + 1].op == IR_SETCC &&
                (ops[ir_idx + 1].r1 == CC_B || ops[ir_idx + 1].r1 == CC_O)) {
                a.subs_rr(false, d, d, s);
            } else {
                a.sub_rr(false, d, d, s);
            }
            break;
        case IR_AND_RR32:  a.and_rr(false, d, d, s); break;
        case IR_OR_RR32:   a.orr_rr(false, d, d, s); break;
        case IR_XOR_RR32:  a.eor_rr(false, d, d, s); break;
        case IR_CMP_RR32:  a.subs_rr(false, A64_ZR, d, s); break;
        case IR_TEST_RR32: a.ands_rr(false, A64_ZR, d, s); break;

        // ---- 64-bit ALU reg-imm ----
        case IR_ADD_RI64: {
            int32_t adj = disp;
            if (d == A64_SP && (adj & 15) != 0) {
                int32_t mag = (adj < 0 ? -adj : adj);
                mag = (mag + 15) & ~15;
                adj = (adj < 0 ? -mag : mag);
            }
            a.add_any_imm(true, d, d, adj);
            break;
        }
        case IR_SUB_RI64: {
            int32_t adj = disp;
            if (d == A64_SP && (adj & 15) != 0) {
                int32_t mag = (adj < 0 ? -adj : adj);
                mag = (mag + 15) & ~15;
                adj = (adj < 0 ? -mag : mag);
            }
            a.add_any_imm(true, d, d, -adj);
            break;
        }
        case IR_OR_RI64:
            if (!emit_a64_logic_imm(a, 0x32000000u, true, d, d, (uint64_t)(int64_t)disp)) {
                a.mov_imm64(A64_IP0, (uint64_t)(int64_t)disp); a.orr_rr(true, d, d, A64_IP0);
            }
            break;
        case IR_AND_RI64:
            if (d == A64_SP) {
                a.mov_rr(true, A64_IP1, A64_SP);
                if (!emit_a64_logic_imm(a, 0x12000000u, true, A64_SP, A64_IP1, (uint64_t)(int64_t)disp)) {
                    a.mov_imm64(A64_IP0, (uint64_t)(int64_t)disp);
                    a.and_rr(true, A64_IP1, A64_IP1, A64_IP0);
                    a.mov_rr(true, A64_SP, A64_IP1);
                }
            } else if (!emit_a64_logic_imm(a, 0x12000000u, true, d, d, (uint64_t)(int64_t)disp)) {
                a.mov_imm64(A64_IP0, (uint64_t)(int64_t)disp);
                a.and_rr(true, d, d, A64_IP0);
            }
            break;
        case IR_XOR_RI64:
            if (!emit_a64_logic_imm(a, 0x52000000u, true, d, d, (uint64_t)(int64_t)disp)) {
                a.mov_imm64(A64_IP0, (uint64_t)(int64_t)disp); a.eor_rr(true, d, d, A64_IP0);
            }
            break;
        case IR_CMP_RI64: {
            int64_t sd = (int64_t)disp;
            if (sd >= 0 && sd < 4096) a.subs_imm(true, A64_ZR, d, (uint32_t)sd);
            else if (sd < 0 && sd > -4096) a.adds_imm(true, A64_ZR, d, (uint32_t)(-sd));
            else if (sd > 0 && (sd & 0xFFF) == 0 && (sd >> 12) < 4096) a.subs_imm(true, A64_ZR, d, (uint32_t)(sd >> 12), true);
            else if (sd < 0 && ((-sd) & 0xFFF) == 0 && ((-sd) >> 12) < 4096) a.adds_imm(true, A64_ZR, d, (uint32_t)((-sd) >> 12), true);
            else { a.mov_imm64(A64_IP0, (uint64_t)sd); a.subs_rr(true, A64_ZR, d, A64_IP0); }
            break;
        }

        // ---- 32-bit ALU reg-imm ----
        case IR_ADD_RI32: a.add_any_imm(false, d, d, disp); break;
        case IR_SUB_RI32: a.add_any_imm(false, d, d, -disp); break;
        case IR_OR_RI32:
            if (!emit_a64_logic_imm(a, 0x32000000u, false, d, d, (uint32_t)disp)) {
                a.mov_imm32(A64_IP0, (uint32_t)disp); a.orr_rr(false, d, d, A64_IP0);
            }
            break;
        case IR_AND_RI32:
            if (!emit_a64_logic_imm(a, 0x12000000u, false, d, d, (uint32_t)disp)) {
                a.mov_imm32(A64_IP0, (uint32_t)disp); a.and_rr(false, d, d, A64_IP0);
            }
            break;
        case IR_XOR_RI32:
            if (!emit_a64_logic_imm(a, 0x52000000u, false, d, d, (uint32_t)disp)) {
                a.mov_imm32(A64_IP0, (uint32_t)disp); a.eor_rr(false, d, d, A64_IP0);
            }
            break;
        case IR_CMP_RI32: {
            int64_t sd = (int64_t)disp;
            if (sd >= 0 && sd < 4096) a.subs_imm(false, A64_ZR, d, (uint32_t)sd);
            else if (sd < 0 && sd > -4096) a.adds_imm(false, A64_ZR, d, (uint32_t)(-sd));
            else if (sd > 0 && (sd & 0xFFF) == 0 && (sd >> 12) < 4096) a.subs_imm(false, A64_ZR, d, (uint32_t)(sd >> 12), true);
            else if (sd < 0 && ((-sd) & 0xFFF) == 0 && ((-sd) >> 12) < 4096) a.adds_imm(false, A64_ZR, d, (uint32_t)((-sd) >> 12), true);
            else { a.mov_imm32(A64_IP0, (uint32_t)disp); a.subs_rr(false, A64_ZR, d, A64_IP0); }
            break;
        }

        // ---- Multiply & Divide (x86 implicit RAX=X9, RDX=X2) ----
        case IR_IMUL_RR64:
            if (ir_idx + 1 < ir_cnt && ops[ir_idx + 1].op == IR_SETCC && ops[ir_idx + 1].r1 == CC_O) {
                a.smulh(A64_IP0, d, s);
                a.mul(true, d, d, s);
                a.asr_imm64(A64_IP1, d, 63);
                a.subs_rr(true, A64_ZR, A64_IP0, A64_IP1);
            } else {
                a.mul(true, d, d, s);
            }
            break;
        case IR_IMUL_RR32:
            if (ir_idx + 1 < ir_cnt && ops[ir_idx + 1].op == IR_SETCC && ops[ir_idx + 1].r1 == CC_O) {
                a.sxtw64(A64_IP0, d);
                a.sxtw64(A64_IP1, s);
                a.mul(true, A64_IP0, A64_IP0, A64_IP1);
                a.mov_rr(false, d, A64_IP0);
                a.sxtw64(A64_IP1, d);
                a.subs_rr(true, A64_ZR, A64_IP0, A64_IP1);
            } else {
                a.mul(false, d, d, s);
            }
            break;
        case IR_IMUL_RRI64: a.mov_imm64(A64_IP0, (uint64_t)(int64_t)disp); a.mul(true, d, s, A64_IP0); break;
        case IR_IDIV64:
            if (a64_reg_dead_next(ir_idx + 1u, ir_cnt, ops, RDX)) {
                a.sdiv(true, A64_X9, A64_X9, d);
            } else {
                a.sdiv(true, A64_IP0, A64_X9, d);
                a.msub(true, A64_X2, A64_IP0, d, A64_X9);
                a.mov_rr(true, A64_X9, A64_IP0);
            }
            break;
        case IR_DIV64:
            if (a64_reg_dead_next(ir_idx + 1u, ir_cnt, ops, RDX)) {
                a.udiv(true, A64_X9, A64_X9, d);
            } else {
                a.udiv(true, A64_IP0, A64_X9, d);
                a.msub(true, A64_X2, A64_IP0, d, A64_X9);
                a.mov_rr(true, A64_X9, A64_IP0);
            }
            break;
        case IR_MUL64:
            a.umulh(A64_IP0, A64_X9, d);
            a.mul(true, A64_X9, A64_X9, d);
            a.mov_rr(true, A64_X2, A64_IP0);
            break;
        case IR_IDIV32:
            if (a64_reg_dead_next(ir_idx + 1u, ir_cnt, ops, RDX)) {
                a.sdiv(false, A64_X9, A64_X9, d);
            } else {
                a.sdiv(false, A64_IP0, A64_X9, d);
                a.msub(false, A64_X2, A64_IP0, d, A64_X9);
                a.mov_rr(false, A64_X9, A64_IP0);
            }
            break;
        case IR_DIV32:
            if (a64_reg_dead_next(ir_idx + 1u, ir_cnt, ops, RDX)) {
                a.udiv(false, A64_X9, A64_X9, d);
            } else {
                a.udiv(false, A64_IP0, A64_X9, d);
                a.msub(false, A64_X2, A64_IP0, d, A64_X9);
                a.mov_rr(false, A64_X9, A64_IP0);
            }
            break;

        // ---- Unary & Shifts (CL = X3) ----
        case IR_NEG64:    a.sub_rr(true, d, A64_ZR, d); break;
        case IR_NOT64:    a.mvn_rr(true, d, d); break;
        case IR_NEG32:    a.sub_rr(false, d, A64_ZR, d); break;
        case IR_NOT32:    a.mvn_rr(false, d, d); break;
        case IR_SHL_CL64: a.lslv(true, d, d, A64_X3); break;
        case IR_SHR_CL64: a.lsrv(true, d, d, A64_X3); break;
        case IR_SAR_CL64: a.asrv(true, d, d, A64_X3); break;
        case IR_SHL_CL32: a.lslv(false, d, d, A64_X3); break;
        case IR_SHR_CL32: a.lsrv(false, d, d, A64_X3); break;
        case IR_SAR_CL32: a.asrv(false, d, d, A64_X3); break;
        case IR_SHL_I64:  a.lsl_imm64(d, d, o.r2); break;
        case IR_SHR_I64:  a.lsr_imm64(d, d, o.r2); break;
        case IR_SAR_I64:  a.asr_imm64(d, d, o.r2); break;

        // ---- Branches & Calls ----
        case IR_SETCC: {
            uint8_t cond = x64_cc_to_a64(o.r1);
            if (ir_idx > 0) {
                uint8_t pop = ops[ir_idx - 1].op;
                if ((pop == IR_ADD_RR64 || pop == IR_ADD_RR32) && o.r1 == CC_B)
                    cond = 0x2u; // ARM64 ADDS carry-out is C=1 (CS)
                else if ((pop == IR_IMUL_RR64 || pop == IR_IMUL_RR32) && o.r1 == CC_O)
                    cond = 0x1u; // NE from high-bits comparison above
            }
            a.cset(s, cond);
            break;
        }
        case IR_JMP:      a.b_imm26(0); break;
        case IR_JCC:      a.b_cond(x64_cc_to_a64(o.r1), 0); break;
        case IR_CALL_SYM: {
            uint32_t nxt = ir_idx + 1u;
            while (nxt < ir_cnt && ops[nxt].op == IR_NOP) nxt++;
            bool has_stk = (nxt < ir_cnt && ops[nxt].op == IR_ADD_RI64 &&
                            ops[nxt].r1 == RSP && ops[nxt].imm >= 16ULL);
            if (has_stk) {
                // AAPCS64 caller ABI: promote [sp+0], [sp+8] -> x6, x7; advance SP by 16 so arg 8+ is at [sp+0]
                a.ldr64(6, A64_SP, 0);
                a.ldr64(7, A64_SP, 8);
                a.add_any_imm(true, A64_SP, A64_SP, 16);
            }
            a.bl_sym((uint32_t)o.imm);
            if (has_stk) a.add_any_imm(true, A64_SP, A64_SP, -16);
            if (!a64_reg_dead_next(ir_idx + 1u, ir_cnt, ops, RAX))
                a.mov_rr(true, A64_X9, A64_X0); // Sync AAPCS64 return X0 -> RAX (X9)
            break;
        }
        case IR_CALL_R64: {
            uint32_t nxt = ir_idx + 1u;
            while (nxt < ir_cnt && ops[nxt].op == IR_NOP) nxt++;
            bool has_stk = (nxt < ir_cnt && ops[nxt].op == IR_ADD_RI64 &&
                            ops[nxt].r1 == RSP && ops[nxt].imm >= 16ULL);
            if (has_stk) {
                a.ldr64(6, A64_SP, 0);
                a.ldr64(7, A64_SP, 8);
                a.add_any_imm(true, A64_SP, A64_SP, 16);
            }
            a.blr(d);
            if (has_stk) a.add_any_imm(true, A64_SP, A64_SP, -16);
            if (!a64_reg_dead_next(ir_idx + 1u, ir_cnt, ops, RAX))
                a.mov_rr(true, A64_X9, A64_X0);
            break;
        }

        // ---- String Copy/Set (RDI=X0, RSI=X1, RCX=X3, RAX=X9) ----
        case IR_REP_MOVSB:
            a.cbz(true, A64_X3, 20);                     // if X3 == 0 skip 5 insns
            a.emit32(0x38401420u | A64_IP0);             // LDRB W16, [X1], #1
            a.emit32(0x38001400u | A64_IP0);             // STRB W16, [X0], #1
            a.subs_imm(true, A64_X3, A64_X3, 1);         // SUBS X3, X3, #1
            a.b_cond(0x1 /* NE */, -12);                 // B.NE -12
            break;
        case IR_REP_STOSB:
            a.cbz(true, A64_X3, 16);                     // if X3 == 0 skip 4 insns
            a.emit32(0x38001400u | A64_X9);              // STRB W9, [X0], #1
            a.subs_imm(true, A64_X3, A64_X3, 1);         // SUBS X3, X3, #1
            a.b_cond(0x1 /* NE */, -8);                  // B.NE -8
            break;

        // ---- Bit Manipulation ----
        case IR_BSWAP32: a.rev(false, d, d); break;
        case IR_BSWAP64: a.rev(true, d, d); break;
        case IR_BSR32:
            a.clz(false, A64_IP0, s);
            a.mov_imm32(d, 31);
            a.sub_rr(false, d, d, A64_IP0);
            break;
        case IR_BSR64:
            a.clz(true, A64_IP0, s);
            a.mov_imm64(d, 63);
            a.sub_rr(true, d, d, A64_IP0);
            break;
        case IR_BSF32:
            a.rbit(false, A64_IP0, s);
            a.clz(false, d, A64_IP0);
            break;
        case IR_BSF64:
            a.rbit(true, A64_IP0, s);
            a.clz(true, d, A64_IP0);
            break;
        case IR_POPCNT32:
            a.mov_rr(false, A64_IP0, s);                 // zero-extend 32->64
            a.fmov_dx(16, A64_IP0);                      // FMOV D16, X16
            a.emit32(0x0E205800u | (16u << 5) | 16u);    // CNT V16.8B, V16.8B
            a.emit32(0x0E31B800u | (16u << 5) | 16u);    // ADDV B16, V16.8B
            a.emit32(0x0E013C00u | (16u << 5) | (d & 31u)); // UMOV Wd, V16.B[0]
            break;
        case IR_POPCNT64:
            a.fmov_dx(16, s);                            // FMOV D16, Xs
            a.emit32(0x0E205800u | (16u << 5) | 16u);    // CNT V16.8B, V16.8B
            a.emit32(0x0E31B800u | (16u << 5) | 16u);    // ADDV B16, V16.8B
            a.emit32(0x0E013C00u | (16u << 5) | (d & 31u)); // UMOV Wd, V16.B[0]
            break;

        // ---- Scalar FP (XMM0..15 -> V0..15) ----
        case IR_MOVSD_RR:    a.fmov_dd(o.r1 & 15u, o.r2 & 15u); break;
        case IR_MOVSS_RR:    a.fmov_ss(o.r1 & 15u, o.r2 & 15u); break;
        case IR_MOVSD_XM:    a.ldr_d(o.r1 & 15u, s, disp); break;
        case IR_MOVSD_MX:    a.str_d(o.r2 & 15u, d, disp); break;
        case IR_MOVSS_XM:    a.ldr_s(o.r1 & 15u, s, disp); break;
        case IR_MOVSS_MX:    a.str_s(o.r2 & 15u, d, disp); break;
        case IR_MOVQ_XR:     a.fmov_dx(o.r1 & 15u, s); break;
        case IR_MOVQ_RX:     a.fmov_xd(d, o.r2 & 15u); break;
        case IR_MOVD_XR:     a.fmov_sw(o.r1 & 15u, s); break;
        case IR_MOVD_RX:     a.fmov_ws(d, o.r2 & 15u); break;
        case IR_ADDSD:       a.fadd_d(o.r1 & 15u, o.r1 & 15u, o.r2 & 15u); break;
        case IR_SUBSD:       a.fsub_d(o.r1 & 15u, o.r1 & 15u, o.r2 & 15u); break;
        case IR_MULSD:       a.fmul_d(o.r1 & 15u, o.r1 & 15u, o.r2 & 15u); break;
        case IR_DIVSD:       a.fdiv_d(o.r1 & 15u, o.r1 & 15u, o.r2 & 15u); break;
        case IR_ADDSS:       a.fadd_s(o.r1 & 15u, o.r1 & 15u, o.r2 & 15u); break;
        case IR_SUBSS:       a.fsub_s(o.r1 & 15u, o.r1 & 15u, o.r2 & 15u); break;
        case IR_MULSS:       a.fmul_s(o.r1 & 15u, o.r1 & 15u, o.r2 & 15u); break;
        case IR_DIVSS:       a.fdiv_s(o.r1 & 15u, o.r1 & 15u, o.r2 & 15u); break;
        case IR_UCOMISD:     a.fcmp_d(o.r1 & 15u, o.r2 & 15u); break;
        case IR_UCOMISS:     a.fcmp_s(o.r1 & 15u, o.r2 & 15u); break;
        case IR_PXOR_XX:     a.eor_v16b(o.r1 & 15u, o.r1 & 15u, o.r2 & 15u); break;
        case IR_CVTSS2SD:    a.fcvt_ds(o.r1 & 15u, o.r2 & 15u); break;
        case IR_CVTSD2SS:    a.fcvt_sd(o.r1 & 15u, o.r2 & 15u); break;
        case IR_CVTSI2SD64:  a.scvtf_dx(o.r1 & 15u, s); break;
        case IR_CVTSI2SS64:  a.scvtf_sx(o.r1 & 15u, s); break;
        case IR_CVTTSD2SI64: a.fcvtzs_xd(d, o.r2 & 15u); break;
        case IR_CVTTSS2SI64: a.fcvtzs_xs(d, o.r2 & 15u); break;

        // ---- 128-bit Packed NEON SIMD (V16..V23 caller-saved scratch; V0..V15 untouched!) ----
        case IR_VLD128:   a.ldr_q(16u + (o.r1 & 7u), s, disp); break;
        case IR_VST128:   a.str_q(16u + (o.r2 & 7u), d, disp); break;
        case IR_VDUP32:   a.dup_v4s(16u + (o.r1 & 7u), s); break;
        case IR_VZERO:    { uint8_t v = 16u + (o.r1 & 7u); a.eor_v16b(v, v, v); break; }
        case IR_VDUP8:    a.dup_v16b(16u + (o.r1 & 7u), s); break;
        case IR_VADD_I8:  { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.add_v16b(vd, vd, vs); break; }
        case IR_VSUB_I8:  { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.sub_v16b(vd, vd, vs); break; }
        case IR_VADD_I32: { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.add_v4s(vd, vd, vs); break; }
        case IR_VSUB_I32: { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.sub_v4s(vd, vd, vs); break; }
        case IR_VMUL_I32: { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.mul_v4s(vd, vd, vs); break; }
        case IR_VAND_128: { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.and_v16b(vd, vd, vs); break; }
        case IR_VOR_128:  { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.orr_v16b(vd, vd, vs); break; }
        case IR_VXOR_128: { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.eor_v16b(vd, vd, vs); break; }
        case IR_VADD_F32: { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.fadd_v4s(vd, vd, vs); break; }
        case IR_VSUB_F32: { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.fsub_v4s(vd, vd, vs); break; }
        case IR_VMUL_F32: { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.fmul_v4s(vd, vd, vs); break; }
        case IR_VADD_F64: { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.fadd_v2d(vd, vd, vs); break; }
        case IR_VSUB_F64: { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.fsub_v2d(vd, vd, vs); break; }
        case IR_VMUL_F64: { uint8_t vd = 16u + (o.r1 & 7u), vs = 16u + (o.r2 & 7u); a.fmul_v2d(vd, vd, vs); break; }
        case IR_VHADD_I32: {
            uint8_t vs = 16u + (o.r2 & 7u);
            a.addv_s_v4s(23u, vs);
            a.umov_ws0(d, 23u);
            break;
        }
        case IR_SW_JUMPTABLE: {
            int64_t min_v = (int64_t)o.imm;
            if (min_v == 0) {
                a.mov_rr(true, A64_IP0, d);
            } else if (min_v > 0 && min_v < 4096) {
                a.sub_imm(true, A64_IP0, d, (uint32_t)min_v);
            } else if (min_v < 0 && -min_v < 4096) {
                a.add_imm(true, A64_IP0, d, (uint32_t)(-min_v));
            } else {
                a.mov_imm64(A64_IP1, (uint64_t)min_v);
                a.sub_rr(true, A64_IP0, d, A64_IP1);
            }
            a.subs_imm(true, A64_ZR, A64_IP0, o.aux);
            break;
        }
        case IR_SW_JT_DEFAULT: {
            a.b_cond(x64_cc_to_a64(CC_AE), 0); // patched in Pass 2 at ir_pos[i]
            a.adr(A64_IP1, 16);                // +4 + 16 = +20 = IR_SW_JT_ENTRY[0]
            a.ldrsw_reg_lsl2(A64_IP0, A64_IP1, A64_IP0);
            a.add_rr(true, A64_IP1, A64_IP1, A64_IP0);
            a.br(A64_IP1);
            break;
        }
        case IR_SW_JT_ENTRY: {
            a.emit32(0u);
            break;
        }
    }
}

__device__ __forceinline__ bool a64_reg_dead_linear(
    uint32_t next_i, uint32_t lim, const IrOp* ops, uint8_t reg)
{
    for (uint32_t k = 0; k < 12u && next_i < lim; k++) {
        const IrOp& nxt = ops[next_i];
        uint8_t op = nxt.op;
        if (op == IR_NOP || op == IR_CLABEL || op == IR_ASM_BARRIER || op == IR_CQO || op == IR_CDQ) {
            next_i++;
            continue;
        }
        if (op == IR_JMP) {
            uint32_t tgt = (uint32_t)nxt.imm;
            if (tgt < lim) { next_i = tgt; continue; }
            return false;
        }
        if (op == IR_RET) return (reg != RAX);
        if (op == IR_LEAVE) return (reg != RAX && reg != RSP && reg != RBP);
        if (op == IR_CALL_SYM) {
            if (reg == RAX || reg == R10 || reg == R11) return true;
            if (reg == RBX || reg == R12 || reg == R13 || reg == R14 || reg == R15) { next_i++; continue; }
            return false;
        }
        if (op == IR_CALL_R64) {
            if ((nxt.r1 & 15u) == reg) return false;
            if (reg == RAX || reg == R10 || reg == R11) return true;
            if (reg == RBX || reg == R12 || reg == R13 || reg == R14 || reg == R15) { next_i++; continue; }
            return false;
        }
        uint8_t r1 = nxt.r1 & 15u;
        uint8_t r2 = nxt.r2 & 15u;
        switch (op) {
            case IR_MOV_RI64: case IR_MOV_RI32: case IR_LEA_RIP_RELOC:
            case IR_MOV_RIP_GOT: case IR_MOV_SYM_32S:
            case IR_MOVQ_RX: case IR_MOVD_RX: case IR_CVTTSD2SI64: case IR_CVTTSS2SI64:
            case IR_VHADD_I32:
                if (r1 == reg) return true;
                next_i++; continue;
            case IR_SETCC:
                if (r2 == reg) return true;
                next_i++; continue;
            case IR_POP:
                if (reg == RSP) return false;
                if (r1 == reg) return true;
                next_i++; continue;
            case IR_MOV_RR64: case IR_MOV_RR32: case IR_LEA:
            case IR_MOV_RM64: case IR_MOV_RM32: case IR_MOVSXD_RM:
            case IR_MOVZX_RM16: case IR_MOVSX_RM16:
            case IR_MOVZX_RM8: case IR_MOVSX_RM8:
            case IR_MOVSX_RR8: case IR_MOVZX_RR8:
            case IR_MOVSX_RR16: case IR_MOVZX_RR16: case IR_MOVSXD_RR:
            case IR_IMUL_RRI64:
            case IR_BSR32: case IR_BSR64: case IR_BSF32: case IR_BSF64:
            case IR_POPCNT32: case IR_POPCNT64:
                if (r2 == reg) return false;
                if (r1 == reg) return true;
                next_i++; continue;
            case IR_MOV_MR64: case IR_MOV_MR32: case IR_MOV_MR16: case IR_MOV_MR8:
                if (r1 == reg || r2 == reg) return false;
                next_i++; continue;
            case IR_ADD_RR64: case IR_SUB_RR64: case IR_AND_RR64: case IR_OR_RR64:
            case IR_XOR_RR64: case IR_IMUL_RR64:
            case IR_ADD_RR32: case IR_SUB_RR32: case IR_AND_RR32: case IR_OR_RR32:
            case IR_XOR_RR32: case IR_IMUL_RR32:
            case IR_CMP_RR64: case IR_CMP_RR32: case IR_TEST_RR64: case IR_TEST_RR32:
                if (r1 == reg || r2 == reg) return false;
                next_i++; continue;
            case IR_ADD_RI64: case IR_SUB_RI64: case IR_AND_RI64: case IR_OR_RI64: case IR_XOR_RI64:
            case IR_ADD_RI32: case IR_SUB_RI32: case IR_AND_RI32: case IR_OR_RI32: case IR_XOR_RI32:
            case IR_CMP_RI64: case IR_CMP_RI32:
            case IR_SHL_I64: case IR_SHR_I64: case IR_SAR_I64:
            case IR_NEG64: case IR_NOT64: case IR_NEG32: case IR_NOT32:
            case IR_BSWAP32: case IR_BSWAP64:
                if (r1 == reg) return false;
                next_i++; continue;
            case IR_SHL_CL64: case IR_SHR_CL64: case IR_SAR_CL64:
            case IR_SHL_CL32: case IR_SHR_CL32: case IR_SAR_CL32:
                if (r1 == reg || reg == RCX) return false;
                next_i++; continue;
            case IR_MOVSD_XM: case IR_MOVSS_XM:
            case IR_MOVQ_XR: case IR_MOVD_XR: case IR_CVTSI2SD64: case IR_CVTSI2SS64:
            case IR_VLD128:
                if (r2 == reg) return false;
                next_i++; continue;
            case IR_MOVSD_MX: case IR_MOVSS_MX: case IR_VST128:
                if (r1 == reg) return false;
                next_i++; continue;
            default:
                return false;
        }
    }
    return false;
}

__device__ __noinline__ bool a64_reg_dead_next(
    uint32_t next_i, uint32_t lim, const IrOp* ops, uint8_t reg)
{
    // Wave 27/28: Iterative 6-slot worklist supporting up to 4 nested JCC splits & 48 steps
    uint32_t wl[6];
    int wn = 1;
    int splits = 0;
    wl[0] = next_i;
    while (wn > 0) {
        uint32_t cur = wl[--wn];
        bool path_dead = false;
        for (uint32_t k = 0; k < 48u && cur < lim; k++) {
            const IrOp& nxt = ops[cur];
            uint8_t op = nxt.op;
            if (op == IR_NOP || op == IR_CLABEL || op == IR_ASM_BARRIER || op == IR_CQO || op == IR_CDQ) {
                cur++;
                continue;
            }
            if (op == IR_JMP) {
                uint32_t tgt = (uint32_t)nxt.imm;
                if (tgt < lim) { cur = tgt; continue; }
                return false;
            }
            if (op == IR_JCC) {
                uint32_t tgt = (uint32_t)nxt.imm;
                if (tgt >= lim || splits >= 4 || wn + 2 > 6) return false;
                wl[wn++] = cur + 1u;
                wl[wn++] = tgt;
                splits++;
                path_dead = true;
                break;
            }
            if (op == IR_RET) { if (reg != RAX) { path_dead = true; break; } return false; }
            if (op == IR_LEAVE) { if (reg != RAX && reg != RSP && reg != RBP) { path_dead = true; break; } return false; }
            if (op == IR_CALL_SYM) {
                if (reg == RAX || reg == R10 || reg == R11) { path_dead = true; break; }
                if (reg == RBX || reg == R12 || reg == R13 || reg == R14 || reg == R15) { cur++; continue; }
                return false;
            }
            if (op == IR_CALL_R64) {
                if ((nxt.r1 & 15u) == reg) return false;
                if (reg == RAX || reg == R10 || reg == R11) { path_dead = true; break; }
                if (reg == RBX || reg == R12 || reg == R13 || reg == R14 || reg == R15) { cur++; continue; }
                return false;
            }
            uint8_t r1 = nxt.r1 & 15u;
            uint8_t r2 = nxt.r2 & 15u;
            switch (op) {
                case IR_MOV_RI64: case IR_MOV_RI32: case IR_LEA_RIP_RELOC:
                case IR_MOV_RIP_GOT: case IR_MOV_SYM_32S:
                case IR_MOVQ_RX: case IR_MOVD_RX: case IR_CVTTSD2SI64: case IR_CVTTSS2SI64:
                case IR_VHADD_I32:
                    if (r1 == reg) { path_dead = true; break; }
                    cur++; continue;
                case IR_SETCC:
                    if (r2 == reg) { path_dead = true; break; }
                    cur++; continue;
                case IR_POP:
                    if (reg == RSP) return false;
                    if (r1 == reg) { path_dead = true; break; }
                    cur++; continue;
                case IR_MOV_RR64: case IR_MOV_RR32: case IR_LEA:
                case IR_MOV_RM64: case IR_MOV_RM32: case IR_MOVSXD_RM:
                case IR_MOVZX_RM16: case IR_MOVSX_RM16:
                case IR_MOVZX_RM8: case IR_MOVSX_RM8:
                case IR_MOVSX_RR8: case IR_MOVZX_RR8:
                case IR_MOVSX_RR16: case IR_MOVZX_RR16: case IR_MOVSXD_RR:
                case IR_IMUL_RRI64:
                case IR_BSR32: case IR_BSR64: case IR_BSF32: case IR_BSF64:
                case IR_POPCNT32: case IR_POPCNT64:
                    if (r2 == reg) return false;
                    if (r1 == reg) { path_dead = true; break; }
                    cur++; continue;
                case IR_MOV_MR64: case IR_MOV_MR32: case IR_MOV_MR16: case IR_MOV_MR8:
                    if (r1 == reg || r2 == reg) return false;
                    cur++; continue;
                case IR_XOR_RR64: case IR_XOR_RR32:
                    if (r1 == r2) {
                        if (r1 == reg) { path_dead = true; break; }
                        cur++; continue;
                    }
                    if (r1 == reg || r2 == reg) return false;
                    cur++; continue;
                case IR_ADD_RR64: case IR_SUB_RR64: case IR_AND_RR64: case IR_OR_RR64:
                case IR_IMUL_RR64:
                case IR_ADD_RR32: case IR_SUB_RR32: case IR_AND_RR32: case IR_OR_RR32:
                case IR_IMUL_RR32:
                case IR_CMP_RR64: case IR_CMP_RR32: case IR_TEST_RR64: case IR_TEST_RR32:
                    if (r1 == reg || r2 == reg) return false;
                    cur++; continue;
                case IR_ADD_RI64: case IR_SUB_RI64: case IR_AND_RI64: case IR_OR_RI64: case IR_XOR_RI64:
                case IR_ADD_RI32: case IR_SUB_RI32: case IR_AND_RI32: case IR_OR_RI32: case IR_XOR_RI32:
                case IR_CMP_RI64: case IR_CMP_RI32:
                case IR_SHL_I64: case IR_SHR_I64: case IR_SAR_I64:
                case IR_NEG64: case IR_NOT64: case IR_NEG32: case IR_NOT32:
                case IR_BSWAP32: case IR_BSWAP64:
                    if (r1 == reg) return false;
                    cur++; continue;
                case IR_SHL_CL64: case IR_SHR_CL64: case IR_SAR_CL64:
                case IR_SHL_CL32: case IR_SHR_CL32: case IR_SAR_CL32:
                    if (r1 == reg || reg == RCX) return false;
                    cur++; continue;
                case IR_MOVSD_XM: case IR_MOVSS_XM:
                case IR_MOVQ_XR: case IR_MOVD_XR: case IR_CVTSI2SD64: case IR_CVTSI2SS64:
                case IR_VLD128:
                    if (r2 == reg) return false;
                    cur++; continue;
                case IR_MOVSD_MX: case IR_MOVSS_MX: case IR_VST128:
                    if (r1 == reg) return false;
                    cur++; continue;
                case IR_ADDSD: case IR_SUBSD: case IR_MULSD: case IR_DIVSD:
                case IR_ADDSS: case IR_SUBSS: case IR_MULSS: case IR_DIVSS:
                case IR_UCOMISD: case IR_UCOMISS:
                case IR_PXOR_XX: case IR_CVTSD2SS: case IR_CVTSS2SD:
                case IR_VZERO: case IR_VADD_I8: case IR_VSUB_I8:
                case IR_VADD_I32: case IR_VSUB_I32: case IR_VMUL_I32:
                case IR_VADD_F32: case IR_VSUB_F32: case IR_VMUL_F32:
                case IR_VADD_F64: case IR_VSUB_F64: case IR_VMUL_F64:
                case IR_VAND_128: case IR_VOR_128: case IR_VXOR_128:
                    cur++; continue;
                default:
                    return false;
            }
            if (path_dead) break;
        }
        if (!path_dead) return false;
    }
    return true;
}

__device__ __noinline__ uint32_t try_emit_postinc_arm64(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* ops, Arm64Asm& a)
{
    auto next_reads_flags = [&](uint32_t after_idx) -> bool {
        while (after_idx < n && ops[after_idx].op == IR_NOP) after_idx++;
        if (after_idx >= n) return false;
        uint8_t nop = ops[after_idx].op;
        return (nop == IR_JCC || nop == IR_SETCC);
    };
    auto match_postinc = [&](uint32_t idx, uint8_t& out_p, uint8_t& out_saved,
                             uint8_t& out_tmp, int64_t& out_delta) -> uint32_t {
        if (idx + 1u >= c_e) return 0u;
        const IrOp& m0 = ops[idx];
        const IrOp& m1 = ops[idx + 1u];
        if (m0.op != IR_MOV_RR64 || (m1.flags & 0x31u) != 0u) return 0u;
        uint8_t r0d = m0.r1 & 15u, r0s = m0.r2 & 15u;
        if (r0d == r0s || r0s == RSP) return 0u;
        bool m1_inc = ((m1.op == IR_ADD_RI64 || m1.op == IR_SUB_RI64) && (m1.r1 & 15u) == r0s) ||
                      (m1.op == IR_LEA && (m1.r1 & 15u) == r0s && (m1.r2 & 15u) == r0s);
        if (m1_inc && (int64_t)m1.imm == (int64_t)(int32_t)m1.imm) {
            out_p = r0s; out_saved = r0d; out_tmp = 0xFFu;
            out_delta = (m1.op == IR_SUB_RI64) ? -(int64_t)(int32_t)m1.imm : (int64_t)(int32_t)m1.imm;
            return 2u;
        }
        if (idx + 3u < c_e && (ops[idx + 2u].flags & 0x31u) == 0u && (ops[idx + 3u].flags & 0x31u) == 0u) {
            const IrOp& m2 = ops[idx + 2u];
            const IrOp& m3 = ops[idx + 3u];
            uint8_t sv = m1.r1 & 15u;
            bool m1_cp = (m1.op == IR_MOV_RR64 && ((m1.r2 & 15u) == r0s || (m1.r2 & 15u) == r0d) &&
                          sv != r0d && sv != r0s);
            bool m2_inc = ((m2.op == IR_ADD_RI64 || m2.op == IR_SUB_RI64) && (m2.r1 & 15u) == r0d) ||
                          (m2.op == IR_LEA && (m2.r1 & 15u) == r0d && (m2.r2 & 15u) == r0d);
            if (m1_cp && m2_inc && m3.op == IR_MOV_RR64 && (m3.r1 & 15u) == r0s && (m3.r2 & 15u) == r0d &&
                (int64_t)m2.imm == (int64_t)(int32_t)m2.imm) {
                out_p = r0s; out_saved = sv; out_tmp = r0d;
                out_delta = (m2.op == IR_SUB_RI64) ? -(int64_t)(int32_t)m2.imm : (int64_t)(int32_t)m2.imm;
                return 4u;
            }
        }
        return 0u;
    };
    uint8_t p1 = 0, sv1 = 0, t1 = 0xFFu;
    int64_t d1 = 0;
    uint32_t len1 = match_postinc(i, p1, sv1, t1, d1);
    if (len1 == 0u) return 0u;
    uint8_t xp1 = x64_to_a64_reg(p1), xsv1 = x64_to_a64_reg(sv1);
    // Wave 28 Dual-Pointer `*dst++ = *src++`: postinc(p1) + postinc(p2) + LOAD + STORE -> 2 insns!
    if (xp1 != A64_SP && d1 >= -256 && d1 <= 255 && i + len1 + 3u < c_e &&
        (ops[i + len1].flags & 0x31u) == 0u) {
        uint8_t p2 = 0, sv2 = 0, t2 = 0xFFu;
        int64_t d2 = 0;
        uint32_t len2 = match_postinc(i + len1, p2, sv2, t2, d2);
        if (len2 > 0u && i + len1 + len2 + 1u < c_e &&
            d2 >= -256 && d2 <= 255 &&
            (ops[i + len1 + len2].flags & 0x31u) == 0u &&
            (ops[i + len1 + len2 + 1u].flags & 0x31u) == 0u &&
            p1 != p2 && sv1 != sv2 && sv1 != p2 && sv2 != p1 &&
            (t2 == 0xFFu || (t2 != sv1 && t2 != p1))) {
            const IrOp& ld = ops[i + len1 + len2];
            const IrOp& st = ops[i + len1 + len2 + 1u];
            uint32_t tot = len1 + len2 + 2u;
            bool is_ld = (ld.op == IR_MOV_RM64 || ld.op == IR_MOV_RM32 || ld.op == IR_MOVSXD_RM ||
                          ld.op == IR_MOVZX_RM16 || ld.op == IR_MOVSX_RM16 ||
                          ld.op == IR_MOVZX_RM8 || ld.op == IR_MOVSX_RM8);
            bool is_st = (st.op == IR_MOV_MR64 || st.op == IR_MOV_MR32 ||
                          st.op == IR_MOV_MR16 || st.op == IR_MOV_MR8);
            if (is_ld && is_st && ld.imm == 0ULL && st.imm == 0ULL && !next_reads_flags(i + tot)) {
                uint8_t ld_b = ld.r2 & 15u, st_b = st.r1 & 15u;
                uint8_t val = ld.r1 & 15u;
                bool match_dir1 = (ld_b == sv2 && st_b == sv1);
                bool match_dir2 = (ld_b == sv1 && st_b == sv2);
                if ((match_dir1 || match_dir2) && (st.r2 & 15u) == val && val != p1 && val != p2) {
                    uint8_t p_src = match_dir1 ? p2 : p1;
                    uint8_t p_dst = match_dir1 ? p1 : p2;
                    int32_t d_src = (int32_t)(match_dir1 ? d2 : d1);
                    int32_t d_dst = (int32_t)(match_dir1 ? d1 : d2);
                    uint8_t xps = x64_to_a64_reg(p_src);
                    uint8_t xpd = x64_to_a64_reg(p_dst);
                    uint8_t xval = x64_to_a64_reg(val);
                    bool dead_ok = (val == sv1 || a64_reg_dead_next(i + tot, n, ops, sv1)) &&
                                   (val == sv2 || a64_reg_dead_next(i + tot, n, ops, sv2)) &&
                                   (t1 == 0xFFu || val == t1 || t1 == sv2 || a64_reg_dead_next(i + tot, n, ops, t1)) &&
                                   (t2 == 0xFFu || val == t2 || a64_reg_dead_next(i + tot, n, ops, t2));
                    if (xps != A64_SP && xpd != A64_SP && xval != A64_SP &&
                        xval != xps && xval != xpd && dead_ok) {
                        if      (ld.op == IR_MOV_RM64)   a.ldr64_post(xval, xps, d_src);
                        else if (ld.op == IR_MOV_RM32)   a.ldr32_post(xval, xps, d_src);
                        else if (ld.op == IR_MOVSXD_RM)  a.ldrsw_post(xval, xps, d_src);
                        else if (ld.op == IR_MOVZX_RM16) a.ldrh_post(xval, xps, d_src);
                        else if (ld.op == IR_MOVSX_RM16) a.ldrsh64_post(xval, xps, d_src);
                        else if (ld.op == IR_MOVZX_RM8)  a.ldrb_post(xval, xps, d_src);
                        else                             a.ldrsb64_post(xval, xps, d_src);
                        if      (st.op == IR_MOV_MR64)   a.str64_post(xval, xpd, d_dst);
                        else if (st.op == IR_MOV_MR32)   a.str32_post(xval, xpd, d_dst);
                        else if (st.op == IR_MOV_MR16)   a.strh_post(xval, xpd, d_dst);
                        else                             a.strb_post(xval, xpd, d_dst);
                        return tot;
                    }
                }
            }
        }
    }
    // Single-pointer post-indexed LOAD/STORE (both 3-op and 5-op forms -> 1 insn!)
    if (xp1 != A64_SP && d1 >= -256 && d1 <= 255 && i + len1 < c_e &&
        (ops[i + len1].flags & 0x31u) == 0u && !next_reads_flags(i + len1 + 1u)) {
        const IrOp& mem = ops[i + len1];
        bool is_ld = (mem.op == IR_MOV_RM64 || mem.op == IR_MOV_RM32 || mem.op == IR_MOVSXD_RM ||
                      mem.op == IR_MOVZX_RM16 || mem.op == IR_MOVSX_RM16 ||
                      mem.op == IR_MOVZX_RM8 || mem.op == IR_MOVSX_RM8);
        bool is_st = (mem.op == IR_MOV_MR64 || mem.op == IR_MOV_MR32 ||
                      mem.op == IR_MOV_MR16 || mem.op == IR_MOV_MR8);
        if (is_ld && (mem.r2 & 15u) == sv1 && mem.imm == 0ULL) {
            uint8_t dstm = mem.r1 & 15u, xdm = x64_to_a64_reg(dstm);
            if (xdm != A64_SP && xdm != xp1 &&
                (dstm == sv1 || a64_reg_dead_next(i + len1 + 1u, n, ops, sv1)) &&
                (t1 == 0xFFu || dstm == t1 || a64_reg_dead_next(i + len1 + 1u, n, ops, t1))) {
                int32_t d = (int32_t)d1;
                if      (mem.op == IR_MOV_RM64)   a.ldr64_post(xdm, xp1, d);
                else if (mem.op == IR_MOV_RM32)   a.ldr32_post(xdm, xp1, d);
                else if (mem.op == IR_MOVSXD_RM)  a.ldrsw_post(xdm, xp1, d);
                else if (mem.op == IR_MOVZX_RM16) a.ldrh_post(xdm, xp1, d);
                else if (mem.op == IR_MOVSX_RM16) a.ldrsh64_post(xdm, xp1, d);
                else if (mem.op == IR_MOVZX_RM8)  a.ldrb_post(xdm, xp1, d);
                else                              a.ldrsb64_post(xdm, xp1, d);
                return len1 + 1u;
            }
        } else if (is_st && (mem.r1 & 15u) == sv1 && (mem.r2 & 15u) != sv1 &&
                   (mem.r2 & 15u) != p1 && (t1 == 0xFFu || (mem.r2 & 15u) != t1) &&
                   mem.imm == 0ULL) {
            uint8_t xvm = x64_to_a64_reg(mem.r2);
            if (xvm != A64_SP && xvm != xp1 &&
                a64_reg_dead_next(i + len1 + 1u, n, ops, sv1) &&
                (t1 == 0xFFu || a64_reg_dead_next(i + len1 + 1u, n, ops, t1))) {
                int32_t d = (int32_t)d1;
                if      (mem.op == IR_MOV_MR64) a.str64_post(xvm, xp1, d);
                else if (mem.op == IR_MOV_MR32) a.str32_post(xvm, xp1, d);
                else if (mem.op == IR_MOV_MR16) a.strh_post(xvm, xp1, d);
                else                            a.strb_post(xvm, xp1, d);
                return len1 + 1u;
            }
        }
    }
    if (len1 == 4u && xp1 != A64_SP && xsv1 != A64_SP &&
        d1 >= -0x7FFF0000LL && d1 <= 0x7FFF0000LL &&
        !next_reads_flags(i + 4u) && a64_reg_dead_next(i + 4u, n, ops, t1)) {
        a.mov_rr(true, xsv1, xp1);
        a.add_any_imm(true, xp1, xp1, (int32_t)d1);
        return 4u;
    }
    return 0u;
}

__device__ __noinline__ uint32_t try_emit_indexed_arm64(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* ops, Arm64Asm& a,
    uint32_t sp_fsz = 0u, const A64ExtRegs* ext = nullptr)
{
    const IrOp& o0 = ops[i];
    if ((o0.flags & 0x30u) != 0u) return 0u;

    auto fix_fp_base = [&](uint8_t base, int32_t off, uint8_t& out_base, int32_t& out_off) {
        if (sp_fsz > 0u && base == A64_FP && off < -256) {
            int32_t soff = (int32_t)sp_fsz + off;
            if (soff >= 0) { out_base = A64_SP; out_off = soff; return; }
        }
        out_base = base;
        out_off  = off;
    };

    auto next_reads_flags = [&](uint32_t after_idx) -> bool {
        while (after_idx < n && ops[after_idx].op == IR_NOP) after_idx++;
        if (after_idx >= n) return false;
        uint8_t nop = ops[after_idx].op;
        return (nop == IR_JCC || nop == IR_SETCC);
    };

    auto try_load_reg = [&](uint32_t load_idx, uint8_t tmp, uint8_t base_a64, uint8_t idx_a64, uint8_t sh) -> bool {
        if (load_idx >= c_e) return false;
        const IrOp& ol = ops[load_idx];
        if ((ol.flags & 1u) != 0u || (ol.flags & 0x30u) != 0u) return false;
        if ((int32_t)(int64_t)ol.imm != 0) return false;
        if (base_a64 == A64_SP || idx_a64 == A64_SP) return false;
        bool is_store = (ol.op == IR_MOV_MR64 || ol.op == IR_MOV_MR32 || ol.op == IR_MOV_MR16 || ol.op == IR_MOV_MR8);
        uint8_t xt = 0u;
        if (is_store) {
            if ((ol.r1 & 15u) != tmp) return false;
            uint8_t val = ol.r2 & 15u;
            if (val == tmp || !a64_reg_dead_next(load_idx + 1u, n, ops, tmp)) return false;
            xt = x64_to_a64_reg(val);
        } else {
            if ((ol.r2 & 15u) != tmp) return false;
            uint8_t dst = ol.r1 & 15u;
            if (dst != tmp && !a64_reg_dead_next(load_idx + 1u, n, ops, tmp)) return false;
            xt = x64_to_a64_reg(dst);
        }
        if (xt == A64_SP) return false;
        uint32_t enc = 0u;
        switch (ol.op) {
            case IR_MOV_RM64:   if (sh == 3u) enc = 0xF8607800u; else if (sh == 0u) enc = 0xF8606800u; break;
            case IR_MOV_RM32:   if (sh == 2u) enc = 0xB8607800u; else if (sh == 0u) enc = 0xB8606800u; break;
            case IR_MOVSXD_RM:  if (sh == 2u) enc = 0xB8A07800u; else if (sh == 0u) enc = 0xB8A06800u; break;
            case IR_MOVZX_RM16: if (sh == 1u) enc = 0x78607800u; else if (sh == 0u) enc = 0x78606800u; break;
            case IR_MOVSX_RM16: if (sh == 1u) enc = 0x78A07800u; else if (sh == 0u) enc = 0x78A06800u; break;
            case IR_MOVZX_RM8:  if (sh == 0u) enc = 0x38606800u; break;
            case IR_MOVSX_RM8:  if (sh == 0u) enc = 0x38A06800u; break;
            case IR_MOV_MR64:   if (sh == 3u) enc = 0xF8207800u; else if (sh == 0u) enc = 0xF8206800u; break;
            case IR_MOV_MR32:   if (sh == 2u) enc = 0xB8207800u; else if (sh == 0u) enc = 0xB8206800u; break;
            case IR_MOV_MR16:   if (sh == 1u) enc = 0x78207800u; else if (sh == 0u) enc = 0x78206800u; break;
            case IR_MOV_MR8:    if (sh == 0u) enc = 0x38206800u; break;
            default: break;
        }
        if (enc == 0u) return false;
        a.emit32(enc | ((uint32_t)(idx_a64 & 31u) << 16) | ((uint32_t)(base_a64 & 31u) << 5) | (uint32_t)(xt & 31u));
        return true;
    };

    // Pattern 1: MOV_RR64 tmp, idx; SHL_I64 tmp, s; ADD_RR64 tmp, base [; LOAD dst, [tmp+0]]
    if (o0.op == IR_MOV_RR64 && i + 2u < c_e) {
        uint8_t tmp = o0.r1 & 15u, idx = o0.r2 & 15u;
        const IrOp& o1 = ops[i + 1u];
        const IrOp& o2 = ops[i + 2u];
        if ((o1.flags & 0x31u) == 0u && (o2.flags & 0x31u) == 0u &&
            o1.op == IR_SHL_I64 && (o1.r1 & 15u) == tmp && o1.r2 <= 63u &&
            o2.op == IR_ADD_RR64 && (o2.r1 & 15u) == tmp && (o2.r2 & 15u) != tmp &&
            !next_reads_flags(i + 3u)) {
            uint8_t base = o2.r2 & 15u;
            uint8_t sh = o1.r2;
            uint8_t xd = x64_to_a64_reg(tmp);
            uint8_t xn = x64_to_a64_reg(base);
            uint8_t xm = x64_to_a64_reg(idx);
            if (xd != A64_SP && xn != A64_SP && xm != A64_SP) {
                if (try_load_reg(i + 3u, tmp, xn, xm, sh)) return 4u;
                // Wave 12A: forward shifted-ADD destination directly into MOV_RR64 / ext_store!
                if (i + 3u < c_e && (ops[i + 3u].flags & 0x31u) == 0u) {
                    const IrOp& o3 = ops[i + 3u];
                    if (o3.op == IR_MOV_RR64 && (o3.r2 & 15u) == tmp &&
                        ((o3.r1 & 15u) == tmp || a64_reg_dead_next(i + 4u, n, ops, tmp))) {
                        uint8_t xdst = x64_to_a64_reg(o3.r1);
                        if (xdst != A64_SP) {
                            a.emit32(0x8B000000u | ((uint32_t)(xm & 31u) << 16) | ((uint32_t)(sh & 63u) << 10) |
                                     ((uint32_t)(xn & 31u) << 5) | (uint32_t)(xdst & 31u));
                            return 4u;
                        }
                    } else if (ext && ext->n > 0 && o3.op == IR_MOV_MR64 &&
                               (o3.r1 & 15u) == RBP && (o3.r2 & 15u) == tmp &&
                               (int32_t)(int64_t)o3.imm < 0 && a64_reg_dead_next(i + 4u, n, ops, tmp)) {
                        int ei = ext->find((int32_t)(int64_t)o3.imm);
                        if (ei >= 0) {
                            uint8_t xdst = ext->a64_reg[ei];
                            a.emit32(0x8B000000u | ((uint32_t)(xm & 31u) << 16) | ((uint32_t)(sh & 63u) << 10) |
                                     ((uint32_t)(xn & 31u) << 5) | (uint32_t)(xdst & 31u));
                            return 4u;
                        }
                    }
                }
                // 3-op shifted ADD: ADD Xtmp, Xbase, Xidx, LSL #sh
                a.emit32(0x8B000000u | ((uint32_t)(xm & 31u) << 16) | ((uint32_t)(sh & 63u) << 10) |
                         ((uint32_t)(xn & 31u) << 5) | (uint32_t)(xd & 31u));
                return 3u;
            }
        }
        // Pattern 2: MOV_RR64 tmp, idx; ADD_RR64 tmp, base; LOAD dst, [tmp+0] (unscaled / byte load)
        if ((o1.flags & 0x31u) == 0u &&
            o1.op == IR_ADD_RR64 && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) != tmp &&
            !next_reads_flags(i + 2u)) {
            uint8_t base = o1.r2 & 15u;
            uint8_t xn = x64_to_a64_reg(base);
            uint8_t xm = x64_to_a64_reg(idx);
            if (xn != A64_SP && xm != A64_SP) {
                if (try_load_reg(i + 2u, tmp, xn, xm, 0u)) return 3u;
            }
        }
    }

    // Wave 23: Pattern 1b: MOV_RR32 tmp, idx; SHL_I64 tmp, 2; LEA_RIP_RELOC base, sym; ADD_RR64 tmp, base; MOV_RM32 dst, [tmp+0]
    // -> adrp/add xbase, sym; ldr wdst, [xbase, widx, uxtw #2] (eliminates BOTH mov w + lsl x!)
    if (o0.op == IR_MOV_RR32 && i + 4u < c_e) {
        uint8_t tmp = o0.r1 & 15u, idx = o0.r2 & 15u;
        const IrOp& o1 = ops[i + 1u];
        const IrOp& o2 = ops[i + 2u];
        const IrOp& o3 = ops[i + 3u];
        const IrOp& o4 = ops[i + 4u];
        if ((o1.flags & 0x31u) == 0u && (o2.flags & 0x31u) == 0u &&
            (o3.flags & 0x31u) == 0u && (o4.flags & 0x31u) == 0u &&
            o1.op == IR_SHL_I64 && (o1.r1 & 15u) == tmp && o1.r2 == 2u &&
            o2.op == IR_LEA_RIP_RELOC && (o2.r1 & 15u) != tmp && (o2.r1 & 15u) != idx &&
            o3.op == IR_ADD_RR64 && (o3.r1 & 15u) == tmp && (o3.r2 & 15u) == (o2.r1 & 15u) &&
            o4.op == IR_MOV_RM32 && (o4.r2 & 15u) == tmp && (int32_t)(int64_t)o4.imm == 0 &&
            !next_reads_flags(i + 5u)) {
            uint8_t base = o2.r1 & 15u, dst = o4.r1 & 15u;
            uint8_t xbase = x64_to_a64_reg(base), xidx = x64_to_a64_reg(idx), xdst = x64_to_a64_reg(dst);
            if (xbase != A64_SP && xidx != A64_SP && xdst != A64_SP &&
                (dst == tmp || a64_reg_dead_next(i + 5u, n, ops, tmp))) {
                a.adrp_add_reloc(xbase, (uint32_t)o2.imm, (int32_t)o2.aux, o2.r2);
                a.emit32(0xB8605800u | ((uint32_t)(xidx & 31u) << 16) | ((uint32_t)(xbase & 31u) << 5) | (uint32_t)(xdst & 31u));
                return 5u;
            }
        }
    }

    // Pattern 3: SHL_I64 tmp, s; ADD_RR64 tmp, base [; LOAD dst, [tmp+0]]
    if (o0.op == IR_SHL_I64 && o0.r2 <= 63u && i + 1u < c_e) {
        uint8_t tmp = o0.r1 & 15u;
        const IrOp& o1 = ops[i + 1u];
        // Wave 23: Pattern 3-skip: SHL_I64 tmp, s; <1 independent LEA_RIP_RELOC or MOV_RR>; ADD_RR64 tmp, base; LOAD/STORE [tmp+0]
        if (i + 3u < c_e && o0.r2 >= 1u && o0.r2 <= 3u &&
            (o1.flags & 0x31u) == 0u && (ops[i + 2u].flags & 0x31u) == 0u && (ops[i + 3u].flags & 0x31u) == 0u) {
            bool o1_lea = (o1.op == IR_LEA_RIP_RELOC && (o1.r1 & 15u) != tmp);
            bool o1_mov = ((o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) &&
                           (o1.r1 & 15u) != tmp && (o1.r2 & 15u) != tmp);
            const IrOp& o2 = ops[i + 2u];
            if ((o1_lea || o1_mov) && o2.op == IR_ADD_RR64 && (o2.r1 & 15u) == tmp && (o2.r2 & 15u) != tmp &&
                !next_reads_flags(i + 3u)) {
                uint8_t base = o2.r2 & 15u;
                uint8_t xd = x64_to_a64_reg(tmp), xn = x64_to_a64_reg(base);
                uint8_t d1 = x64_to_a64_reg(o1.r1), s1 = o1_mov ? x64_to_a64_reg(o1.r2) : 0u;
                if (xd != A64_SP && xn != A64_SP && d1 != A64_SP && (!o1_mov || s1 != A64_SP)) {
                    uint32_t saved_pos = a.pos;
                    uint32_t saved_rel = a.num_relocs;
                    if (o1_lea) a.adrp_add_reloc(d1, (uint32_t)o1.imm, (int32_t)o1.aux, o1.r2);
                    else        a.mov_rr(o1.op == IR_MOV_RR64, d1, s1);
                    if (try_load_reg(i + 3u, tmp, xn, xd, o0.r2)) return 4u;
                    a.pos = saved_pos;
                    a.num_relocs = saved_rel;
                }
            }
        }
        if ((o1.flags & 0x31u) == 0u &&
            o1.op == IR_ADD_RR64 && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) != tmp &&
            !next_reads_flags(i + 2u)) {
            uint8_t base = o1.r2 & 15u;
            uint8_t sh = o0.r2;
            uint8_t xd = x64_to_a64_reg(tmp);
            uint8_t xn = x64_to_a64_reg(base);
            if (xd != A64_SP && xn != A64_SP) {
                if (try_load_reg(i + 2u, tmp, xn, xd, sh)) return 3u;
                // Wave 12A: forward shifted-ADD destination directly into MOV_RR64 / ext_store!
                if (i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
                    const IrOp& o2 = ops[i + 2u];
                    if (o2.op == IR_MOV_RR64 && (o2.r2 & 15u) == tmp &&
                        ((o2.r1 & 15u) == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                        uint8_t xdst = x64_to_a64_reg(o2.r1);
                        if (xdst != A64_SP) {
                            a.emit32(0x8B000000u | ((uint32_t)(xd & 31u) << 16) | ((uint32_t)(sh & 63u) << 10) |
                                     ((uint32_t)(xn & 31u) << 5) | (uint32_t)(xdst & 31u));
                            return 3u;
                        }
                    } else if (ext && ext->n > 0 && o2.op == IR_MOV_MR64 &&
                               (o2.r1 & 15u) == RBP && (o2.r2 & 15u) == tmp &&
                               (int32_t)(int64_t)o2.imm < 0 && a64_reg_dead_next(i + 3u, n, ops, tmp)) {
                        int ei = ext->find((int32_t)(int64_t)o2.imm);
                        if (ei >= 0) {
                            uint8_t xdst = ext->a64_reg[ei];
                            a.emit32(0x8B000000u | ((uint32_t)(xd & 31u) << 16) | ((uint32_t)(sh & 63u) << 10) |
                                     ((uint32_t)(xn & 31u) << 5) | (uint32_t)(xdst & 31u));
                            return 3u;
                        }
                    }
                }
                a.emit32(0x8B000000u | ((uint32_t)(xd & 31u) << 16) | ((uint32_t)(sh & 63u) << 10) |
                         ((uint32_t)(xn & 31u) << 5) | (uint32_t)(xd & 31u));
                return 2u;
            }
        }
    }

    // Pattern 4: Bare 2-op ADD_RR64 tmp, other; LOAD/STORE [tmp+0]
    if (o0.op == IR_ADD_RR64 && i + 1u < c_e && !next_reads_flags(i + 2u)) {
        uint8_t tmp = o0.r1 & 15u, other = o0.r2 & 15u;
        uint8_t xn = x64_to_a64_reg(tmp);
        uint8_t xm = x64_to_a64_reg(other);
        if (try_load_reg(i + 1u, tmp, xn, xm, 0u)) return 2u;
    }

    // Pattern 5: LEA tmp, [base+imm] OR ADD_RI64/SUB_RI64 tmp, imm; LOAD/STORE [tmp+off] -> 1-insn LDR/STR [base, #(imm+off)]
    if ((o0.op == IR_LEA || o0.op == IR_ADD_RI64 || o0.op == IR_SUB_RI64) && i + 1u < c_e &&
        (o0.op == IR_LEA || !next_reads_flags(i + 2u))) {
        const IrOp& o1 = ops[i + 1u];
        if ((o1.flags & 0x31u) == 0u) {
            uint8_t tmp = o0.r1 & 15u;
            uint8_t base = (o0.op == IR_LEA) ? (o0.r2 & 15u) : tmp;
            uint8_t xb = x64_to_a64_reg(base);
            int64_t o0_imm = (o0.op == IR_SUB_RI64) ? -(int64_t)(int32_t)o0.imm : (int64_t)(int32_t)o0.imm;
            int64_t total64 = o0_imm + (int64_t)(int32_t)o1.imm;
            if (xb != A64_SP && total64 >= -256 && total64 <= 32760) {
                int32_t tot = (int32_t)total64;
                bool fp_ok = (xb != A64_FP) || (tot < 0 && (!ext || ext->n == 0 || ext->find(tot) < 0));
                if (fp_ok) {
                    bool is_st = (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 || o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8);
                    bool is_ld = (o1.op == IR_MOV_RM64 || o1.op == IR_MOV_RM32 || o1.op == IR_MOVSXD_RM ||
                                  o1.op == IR_MOVZX_RM16 || o1.op == IR_MOVSX_RM16 || o1.op == IR_MOVZX_RM8 || o1.op == IR_MOVSX_RM8);
                    if (is_ld && (o1.r2 & 15u) == tmp) {
                        uint8_t dst = o1.r1 & 15u, xd = x64_to_a64_reg(dst);
                        uint8_t sh = (o1.op == IR_MOV_RM64) ? 3u : ((o1.op == IR_MOV_RM32 || o1.op == IR_MOVSXD_RM) ? 2u : ((o1.op == IR_MOVZX_RM16 || o1.op == IR_MOVSX_RM16) ? 1u : 0u));
                        uint32_t sc = 1u << sh;
                        bool fits = (tot >= -256 && tot <= 255) || (tot >= 0 && ((uint32_t)tot & (sc - 1u)) == 0 && ((uint32_t)tot >> sh) < 4096u);
                        if (fits && xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                            if      (o1.op == IR_MOV_RM64)   a.ldr64(xd, xb, tot);
                            else if (o1.op == IR_MOV_RM32)   a.ldr32(xd, xb, tot);
                            else if (o1.op == IR_MOVSXD_RM)  a.ldrsw(xd, xb, tot);
                            else if (o1.op == IR_MOVZX_RM16) a.ldrh(xd, xb, tot);
                            else if (o1.op == IR_MOVSX_RM16) a.ldrsh64(xd, xb, tot);
                            else if (o1.op == IR_MOVZX_RM8)  a.ldrb(xd, xb, tot);
                            else                             a.ldrsb64(xd, xb, tot);
                            return 2u;
                        }
                    } else if (is_st && (o1.r1 & 15u) == tmp) {
                        uint8_t val = o1.r2 & 15u, xv = x64_to_a64_reg(val);
                        uint8_t sh = (o1.op == IR_MOV_MR64) ? 3u : ((o1.op == IR_MOV_MR32) ? 2u : ((o1.op == IR_MOV_MR16) ? 1u : 0u));
                        uint32_t sc = 1u << sh;
                        bool fits = (tot >= -256 && tot <= 255) || (tot >= 0 && ((uint32_t)tot & (sc - 1u)) == 0 && ((uint32_t)tot >> sh) < 4096u);
                        if (fits && xv != A64_SP && val != tmp && a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                            if      (o1.op == IR_MOV_MR64) a.str64(xv, xb, tot);
                            else if (o1.op == IR_MOV_MR32) a.str32(xv, xb, tot);
                            else if (o1.op == IR_MOV_MR16) a.strh(xv, xb, tot);
                            else                           a.strb(xv, xb, tot);
                            return 2u;
                        }
                    }
                }
            }
        }
    }

    // Pattern 5b: MOV_RI64/32 tmp, 0; STORE [base, disp], tmp -> 1-insn STR* wzr/xzr
    if ((o0.op == IR_MOV_RI64 || o0.op == IR_MOV_RI32) && o0.imm == 0ULL && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u;
        if ((o1.flags & 0x31u) == 0u &&
            (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 || o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
            (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp &&
            a64_reg_dead_next(i + 2u, n, ops, tmp)) {
            uint8_t base = o1.r1 & 15u, xb = x64_to_a64_reg(base);
            int32_t disp = (int32_t)(int64_t)o1.imm;
            bool is_ext_slot = (xb == A64_FP && disp < 0 && ext && ext->n > 0 && ext->find(disp) >= 0);
            if (xb != A64_SP && !is_ext_slot) {
                uint8_t mb; int32_t mo; fix_fp_base(xb, disp, mb, mo);
                if      (o1.op == IR_MOV_MR64) a.str64(A64_ZR, mb, mo);
                else if (o1.op == IR_MOV_MR32) a.str32(A64_ZR, mb, mo);
                else if (o1.op == IR_MOV_MR16) a.strh(A64_ZR, mb, mo);
                else                           a.strb(A64_ZR, mb, mo);
                return 2u;
            }
        }
    }

    // Pattern 5c: MOV_RR64/32 tmp, src; MOV_RR64/32 dst, tmp -> 1-insn MOV dst, src (or 0-insn if dst==src && 64b)
    if ((o0.op == IR_MOV_RR64 || o0.op == IR_MOV_RR32) && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u, src = o0.r2 & 15u;
        if ((o1.flags & 0x31u) == 0u &&
            (o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) &&
            (o1.r2 & 15u) == tmp &&
            (o0.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32)) {
            uint8_t dst = o1.r1 & 15u;
            uint8_t xd = x64_to_a64_reg(dst), xs = x64_to_a64_reg(src);
            if (xd != A64_SP && xs != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                bool is64 = (o1.op == IR_MOV_RR64);
                if (!is64 || xd != xs) a.mov_rr(is64, xd, xs);
                return 2u;
            }
        }
        // Pattern 5d (Wave 12A): MOV_RR64/32 tmp, src; STORE [base, disp], tmp -> 1-insn STR* src, [base, disp]
        if ((o1.flags & 0x31u) == 0u &&
            (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 || o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
            (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp &&
            (o0.op == IR_MOV_RR64 || o1.op != IR_MOV_MR64) &&
            a64_reg_dead_next(i + 2u, n, ops, tmp)) {
            uint8_t base = o1.r1 & 15u, xb = x64_to_a64_reg(base), xs = x64_to_a64_reg(src);
            int32_t disp = (int32_t)(int64_t)o1.imm;
            bool is_ext_slot = (xb == A64_FP && disp < 0 && ext && ext->n > 0 && ext->find(disp) >= 0);
            if (xb != A64_SP && xs != A64_SP && !is_ext_slot) {
                uint8_t mb; int32_t mo; fix_fp_base(xb, disp, mb, mo);
                if      (o1.op == IR_MOV_MR64) a.str64(xs, mb, mo);
                else if (o1.op == IR_MOV_MR32) a.str32(xs, mb, mo);
                else if (o1.op == IR_MOV_MR16) a.strh(xs, mb, mo);
                else                           a.strb(xs, mb, mo);
                return 2u;
            }
        }
        // Pattern 5e (Wave 24): MOV_RR64 tmp, src; LOAD/STORE [tmp, disp] -> 1-insn LDR*/STR* [src, disp]
        if (o0.op == IR_MOV_RR64 && (o1.flags & 0x31u) == 0u) {
            uint8_t xs = x64_to_a64_reg(src);
            int32_t disp = (int32_t)(int64_t)o1.imm;
            bool is_ext_slot = (xs == A64_FP && disp < 0 && ext && ext->n > 0 && ext->find(disp) >= 0);
            if (xs != A64_SP && !is_ext_slot) {
                bool is_ld = (o1.op == IR_MOV_RM64 || o1.op == IR_MOV_RM32 || o1.op == IR_MOVSXD_RM ||
                              o1.op == IR_MOVZX_RM16 || o1.op == IR_MOVSX_RM16 ||
                              o1.op == IR_MOVZX_RM8 || o1.op == IR_MOVSX_RM8);
                bool is_st = (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 ||
                              o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8);
                if (is_ld && (o1.r2 & 15u) == tmp) {
                    uint8_t dst = o1.r1 & 15u, xd = x64_to_a64_reg(dst);
                    if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                        uint8_t mb; int32_t mo; fix_fp_base(xs, disp, mb, mo);
                        if      (o1.op == IR_MOV_RM64)   a.ldr64(xd, mb, mo);
                        else if (o1.op == IR_MOV_RM32)   a.ldr32(xd, mb, mo);
                        else if (o1.op == IR_MOVSXD_RM)  a.ldrsw(xd, mb, mo);
                        else if (o1.op == IR_MOVZX_RM16) a.ldrh(xd, mb, mo);
                        else if (o1.op == IR_MOVSX_RM16) a.ldrsh64(xd, mb, mo);
                        else if (o1.op == IR_MOVZX_RM8)  a.ldrb(xd, mb, mo);
                        else                             a.ldrsb64(xd, mb, mo);
                        return 2u;
                    }
                } else if (is_st && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) != tmp &&
                           a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                    uint8_t xv = x64_to_a64_reg(o1.r2);
                    if (xv != A64_SP) {
                        uint8_t mb; int32_t mo; fix_fp_base(xs, disp, mb, mo);
                        if      (o1.op == IR_MOV_MR64) a.str64(xv, mb, mo);
                        else if (o1.op == IR_MOV_MR32) a.str32(xv, mb, mo);
                        else if (o1.op == IR_MOV_MR16) a.strh(xv, mb, mo);
                        else                           a.strb(xv, mb, mo);
                        return 2u;
                    }
                }
            }
        }
        // Pattern 5e2 (Wave 26/28): Scalar post-increment `*p++` & dual-pointer `*dst++ = *src++`
        if (o0.op == IR_MOV_RR64 && tmp != src && src != RSP) {
            uint32_t pi = try_emit_postinc_arm64(i, c_e, n, ops, a);
            if (pi > 0u) return pi;
        }
        // Pattern 5f (Wave 26): MOV_RR64/32 tmp, src; CMP_RI/CMP_RR/TEST_RR (tmp, ...) -> 1-insn cmp/tst src, ...
        if ((o1.flags & 0x31u) == 0u && a64_reg_dead_next(i + 2u, n, ops, tmp)) {
            uint8_t xs = x64_to_a64_reg(src);
            if (xs != A64_SP) {
                if ((o1.op == IR_CMP_RI64 || o1.op == IR_CMP_RI32) && (o1.r1 & 15u) == tmp &&
                    (o1.op == IR_CMP_RI32 || o0.op == IR_MOV_RR64)) {
                    bool op64 = (o1.op == IR_CMP_RI64);
                    int64_t sd = (int64_t)(int32_t)o1.imm;
                    if (sd >= 0 && sd < 4096) { a.subs_imm(op64, A64_ZR, xs, (uint32_t)sd); return 2u; }
                    if (sd < 0 && sd > -4096) { a.adds_imm(op64, A64_ZR, xs, (uint32_t)(-sd)); return 2u; }
                }
                if ((o1.op == IR_CMP_RR64 || o1.op == IR_CMP_RR32 || o1.op == IR_TEST_RR64 || o1.op == IR_TEST_RR32) &&
                    ((o1.r1 & 15u) == tmp || (o1.r2 & 15u) == tmp)) {
                    bool op64 = (o1.op == IR_CMP_RR64 || o1.op == IR_TEST_RR64);
                    if (!op64 || o0.op == IR_MOV_RR64) {
                        uint8_t xr1 = ((o1.r1 & 15u) == tmp) ? xs : x64_to_a64_reg(o1.r1);
                        uint8_t xr2 = ((o1.r2 & 15u) == tmp) ? xs : x64_to_a64_reg(o1.r2);
                        if (xr1 != A64_SP && xr2 != A64_SP) {
                            if (o1.op == IR_CMP_RR64 || o1.op == IR_CMP_RR32) a.subs_rr(op64, A64_ZR, xr1, xr2);
                            else                                              a.ands_rr(op64, A64_ZR, xr1, xr2);
                            return 2u;
                        }
                    }
                }
            }
        }
    }

    // Pattern 5g (Wave 26): IR_SETCC cc, tmp; MOV_RR64/32 dst, tmp -> 1-insn `cset wdst, cc`
    if (o0.op == IR_SETCC && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r2 & 15u;
        if ((o1.flags & 0x31u) == 0u && (o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) &&
            (o1.r2 & 15u) == tmp) {
            uint8_t dst = o1.r1 & 15u, xd = x64_to_a64_reg(dst);
            if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                uint8_t cond = x64_cc_to_a64(o0.r1);
                if (i > 0u) {
                    uint8_t pop = ops[i - 1u].op;
                    if ((pop == IR_ADD_RR64 || pop == IR_ADD_RR32) && o0.r1 == CC_B) cond = 0x2u;
                    else if ((pop == IR_IMUL_RR64 || pop == IR_IMUL_RR32) && o0.r1 == CC_O) cond = 0x1u;
                }
                a.cset(xd, cond);
                return 2u;
            }
        }
    }

    // Pattern 6: SHR_I64 tmp, k; AND_RI64/32 tmp, (2^w - 1) -> 1-insn UBFX
    if (o0.op == IR_SHR_I64 && o0.r2 > 0u && o0.r2 < 64u && i + 1u < c_e && !next_reads_flags(i + 2u)) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u;
        if ((o1.flags & 0x31u) == 0u && (o1.op == IR_AND_RI64 || o1.op == IR_AND_RI32) && (o1.r1 & 15u) == tmp) {
            uint64_t mask = (o1.op == IR_AND_RI32) ? (uint64_t)(uint32_t)o1.imm : (uint64_t)(int64_t)(int32_t)o1.imm;
            if (mask > 0ULL && (mask & (mask + 1ULL)) == 0ULL) {
                uint8_t w = (uint8_t)__popcll(mask);
                uint8_t lsb = o0.r2;
                uint8_t xd = x64_to_a64_reg(tmp);
                if (xd != A64_SP && (uint32_t)lsb + (uint32_t)w <= 64u && w < 64u) {
                    a.ubfx(true, xd, xd, lsb, w);
                    return 2u;
                }
            }
        }
    }

    // Pattern 7: IMUL_RR64/32 t, a; ADD/SUB_RR64/32 d, t -> 1-insn MADD/MSUB
    if ((o0.op == IR_IMUL_RR64 || o0.op == IR_IMUL_RR32) && i + 1u < c_e && !next_reads_flags(i + 2u)) {
        const IrOp& o1 = ops[i + 1u];
        bool sf = (o0.op == IR_IMUL_RR64);
        uint8_t t = o0.r1 & 15u, m = o0.r2 & 15u;
        if ((o1.flags & 0x31u) == 0u && (o1.r2 & 15u) == t &&
            ((sf && (o1.op == IR_ADD_RR64 || o1.op == IR_SUB_RR64)) ||
             (!sf && (o1.op == IR_ADD_RR32 || o1.op == IR_SUB_RR32)))) {
            uint8_t d = o1.r1 & 15u;
            if (d != t && a64_reg_dead_next(i + 2u, n, ops, t)) {
                uint8_t xd = x64_to_a64_reg(d), xt = x64_to_a64_reg(t), xm = x64_to_a64_reg(m);
                if (xd != A64_SP && xt != A64_SP && xm != A64_SP) {
                    if (o1.op == IR_ADD_RR64 || o1.op == IR_ADD_RR32) a.madd(sf, xd, xt, xm, xd);
                    else                                              a.msub(sf, xd, xt, xm, xd);
                    return 2u;
                }
            }
        }
    }

    // Pattern 8a (Wave 25): 4-op 128-bit NEON copy + dual pointer advance -> 2-insn post-indexed ldr_q_post + str_q_post!
    if (o0.op == IR_VLD128 && (int32_t)(int64_t)o0.imm == 0 && i + 3u < c_e &&
        (ops[i + 1u].flags & 0x31u) == 0u && (ops[i + 2u].flags & 0x31u) == 0u && (ops[i + 3u].flags & 0x31u) == 0u &&
        !next_reads_flags(i + 4u)) {
        const IrOp& o1 = ops[i + 1u];
        const IrOp& o2 = ops[i + 2u];
        const IrOp& o3 = ops[i + 3u];
        if (o1.op == IR_VST128 && (int32_t)(int64_t)o1.imm == 0 &&
            (o2.op == IR_ADD_RI64 || o2.op == IR_SUB_RI64) &&
            (o3.op == IR_ADD_RI64 || o3.op == IR_SUB_RI64)) {
            uint8_t src_r = o0.r2 & 15u, dst_r = o1.r1 & 15u;
            uint8_t p2 = o2.r1 & 15u, p3 = o3.r1 & 15u;
            if (src_r != dst_r && src_r != RSP && dst_r != RSP &&
                ((p2 == src_r && p3 == dst_r) || (p2 == dst_r && p3 == src_r))) {
                int64_t d2 = (o2.op == IR_SUB_RI64) ? -(int64_t)(int32_t)o2.imm : (int64_t)(int32_t)o2.imm;
                int64_t d3 = (o3.op == IR_SUB_RI64) ? -(int64_t)(int32_t)o3.imm : (int64_t)(int32_t)o3.imm;
                int64_t dsrc = (p2 == src_r) ? d2 : d3;
                int64_t ddst = (p2 == dst_r) ? d2 : d3;
                uint8_t xsrc = x64_to_a64_reg(src_r), xdst = x64_to_a64_reg(dst_r);
                if (xsrc != A64_SP && xdst != A64_SP &&
                    dsrc >= -256 && dsrc <= 255 && ddst >= -256 && ddst <= 255) {
                    a.ldr_q_post(16u + (o0.r1 & 7u), xsrc, (int32_t)dsrc);
                    a.str_q_post(16u + (o1.r2 & 7u), xdst, (int32_t)ddst);
                    return 4u;
                }
            }
        }
    }
    // Pattern 8b (Wave 25): 2-op single 128-bit NEON load/store + pointer advance -> 1-insn post-indexed ldr_q_post/str_q_post
    if ((o0.op == IR_VLD128 || o0.op == IR_VST128) && (int32_t)(int64_t)o0.imm == 0 && i + 1u < c_e &&
        (ops[i + 1u].flags & 0x31u) == 0u && !next_reads_flags(i + 2u)) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t base_r = (o0.op == IR_VLD128) ? (o0.r2 & 15u) : (o0.r1 & 15u);
        if ((o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64) && (o1.r1 & 15u) == base_r && base_r != RSP) {
            int64_t delta = (o1.op == IR_SUB_RI64) ? -(int64_t)(int32_t)o1.imm : (int64_t)(int32_t)o1.imm;
            uint8_t xb = x64_to_a64_reg(base_r);
            if (xb != A64_SP && delta >= -256 && delta <= 255) {
                if (o0.op == IR_VLD128) a.ldr_q_post(16u + (o0.r1 & 7u), xb, (int32_t)delta);
                else                    a.str_q_post(16u + (o0.r2 & 7u), xb, (int32_t)delta);
                return 2u;
            }
        }
    }

    // Pattern 9 (Wave 37): ADRP + LDR/STR [base, :lo12:sym] fusion (R_AARCH64_LDST{8,16,32,64}_ABS_LO12_NC)
    // Eliminates `add xbase, xbase, :lo12:sym` on global/static/rodata scalar loads & stores,
    // optionally skipping 1 independent non-touching load/mov op between ADRP and LDR/STR.
    if (o0.op == IR_LEA_RIP_RELOC && i + 1u < c_e) {
        uint8_t base = o0.r1 & 15u;
        uint8_t xbase = x64_to_a64_reg(base);
        int32_t addend = (int32_t)o0.aux;
        uint32_t tid = (uint32_t)o0.imm;
        uint8_t tkind = o0.r2;
        if (xbase != A64_SP) {
            for (uint32_t skip = 0u; skip <= 1u; skip++) {
                uint32_t mi = i + 1u + skip;
                if (mi >= c_e) break;
                if ((ops[mi].flags & 0x31u) != 0u) break;
                if (skip == 1u) {
                    const IrOp& mid = ops[i + 1u];
                    if ((mid.flags & 0x31u) != 0u) break;
                    bool mid_ok = false;
                    uint8_t mr1 = mid.r1 & 15u, mr2 = mid.r2 & 15u;
                    if ((mid.op == IR_MOV_RM64 || mid.op == IR_MOV_RM32 || mid.op == IR_MOVSXD_RM ||
                         mid.op == IR_MOVZX_RM16 || mid.op == IR_MOVSX_RM16 ||
                         mid.op == IR_MOVZX_RM8 || mid.op == IR_MOVSX_RM8) &&
                        mr1 != base && mr2 != base && mr2 != RBP && mr2 != RSP &&
                        x64_to_a64_reg(mr1) != A64_SP && x64_to_a64_reg(mr2) != A64_SP) {
                        mid_ok = true;
                    } else if ((mid.op == IR_MOV_RR64 || mid.op == IR_MOV_RR32) &&
                               mr1 != base && mr2 != base &&
                               x64_to_a64_reg(mr1) != A64_SP && x64_to_a64_reg(mr2) != A64_SP) {
                        mid_ok = true;
                    } else if ((mid.op == IR_MOV_RI32 || mid.op == IR_MOV_RI64) &&
                               mr1 != base && x64_to_a64_reg(mr1) != A64_SP) {
                        mid_ok = true;
                    }
                    if (!mid_ok) break;
                }
                const IrOp& om = ops[mi];
                if ((int32_t)(int64_t)om.imm != 0) continue;
                uint32_t base_op = 0u;
                uint8_t tag = 0u, align = 0u;
                bool is_ld = false;
                switch (om.op) {
                    case IR_MOV_RM64:   base_op = 0xF9400000u; tag = R_ARM64_LDST64_LO12_TAG; align = 8u; is_ld = true; break;
                    case IR_MOV_RM32:   base_op = 0xB9400000u; tag = R_ARM64_LDST32_LO12_TAG; align = 4u; is_ld = true; break;
                    case IR_MOVSXD_RM:  base_op = 0xB9800000u; tag = R_ARM64_LDST32_LO12_TAG; align = 4u; is_ld = true; break;
                    case IR_MOVZX_RM16: base_op = 0x79400000u; tag = R_ARM64_LDST16_LO12_TAG; align = 2u; is_ld = true; break;
                    case IR_MOVSX_RM16: base_op = 0x79800000u; tag = R_ARM64_LDST16_LO12_TAG; align = 2u; is_ld = true; break;
                    case IR_MOVZX_RM8:  base_op = 0x39400000u; tag = R_ARM64_LDST8_LO12_TAG;  align = 1u; is_ld = true; break;
                    case IR_MOVSX_RM8:  base_op = 0x39800000u; tag = R_ARM64_LDST8_LO12_TAG;  align = 1u; is_ld = true; break;
                    case IR_MOV_MR64:   base_op = 0xF9000000u; tag = R_ARM64_LDST64_LO12_TAG; align = 8u; is_ld = false; break;
                    case IR_MOV_MR32:   base_op = 0xB9000000u; tag = R_ARM64_LDST32_LO12_TAG; align = 4u; is_ld = false; break;
                    case IR_MOV_MR16:   base_op = 0x79000000u; tag = R_ARM64_LDST16_LO12_TAG; align = 2u; is_ld = false; break;
                    case IR_MOV_MR8:    base_op = 0x39000000u; tag = R_ARM64_LDST8_LO12_TAG;  align = 1u; is_ld = false; break;
                    default: break;
                }
                if (base_op == 0u) continue;
                bool align_ok = (align == 1u) ||
                    (((addend & (int32_t)(align - 1u)) == 0) &&
                     (tkind == REL_SYM || ((tid & (uint32_t)(align - 1u)) == 0u)));
                if (!align_ok) continue;
                uint8_t rt_x64 = 0u;
                if (is_ld) {
                    if ((om.r2 & 15u) != base) continue;
                    rt_x64 = om.r1 & 15u;
                    if (rt_x64 != base && !a64_reg_dead_next(mi + 1u, n, ops, base)) continue;
                } else {
                    if ((om.r1 & 15u) != base) continue;
                    rt_x64 = om.r2 & 15u;
                    if (rt_x64 == base || !a64_reg_dead_next(mi + 1u, n, ops, base)) continue;
                }
                uint8_t xrt = x64_to_a64_reg(rt_x64);
                if (xrt == A64_SP) continue;
                a.adrp_reloc(xbase, tid, addend, tkind);
                if (skip == 1u) {
                    const IrOp& mid = ops[i + 1u];
                    uint8_t md = x64_to_a64_reg(mid.r1), ms = x64_to_a64_reg(mid.r2);
                    int32_t mdisp = (int32_t)(int64_t)mid.imm;
                    if      (mid.op == IR_MOV_RM64)   a.ldr64(md, ms, mdisp);
                    else if (mid.op == IR_MOV_RM32)   a.ldr32(md, ms, mdisp);
                    else if (mid.op == IR_MOVSXD_RM)  a.ldrsw(md, ms, mdisp);
                    else if (mid.op == IR_MOVZX_RM16) a.ldrh(md, ms, mdisp);
                    else if (mid.op == IR_MOVSX_RM16) a.ldrsh64(md, ms, mdisp);
                    else if (mid.op == IR_MOVZX_RM8)  a.ldrb(md, ms, mdisp);
                    else if (mid.op == IR_MOVSX_RM8)  a.ldrsb64(md, ms, mdisp);
                    else if (mid.op == IR_MOV_RR64)   a.mov_rr(true, md, ms);
                    else if (mid.op == IR_MOV_RR32)   a.mov_rr(false, md, ms);
                    else if (mid.op == IR_MOV_RI32)   a.mov_imm32(md, (uint32_t)mid.imm);
                    else                              a.mov_imm64(md, mid.imm);
                }
                a.ldst_lo12_reloc(base_op, xrt, xbase, tid, addend, tkind, tag);
                return 2u + skip;
            }
        }
    }
    return 0u;
}

__device__ __forceinline__ bool a64_is_alu3_op(uint8_t op, bool& is64, bool& uses_r2, bool& uses_cl)
{
    uses_r2 = false; uses_cl = false;
    switch (op) {
        case IR_ADD_RR64: case IR_SUB_RR64: case IR_AND_RR64: case IR_OR_RR64:
        case IR_XOR_RR64: case IR_IMUL_RR64:
            is64 = true; uses_r2 = true; return true;
        case IR_ADD_RR32: case IR_SUB_RR32: case IR_AND_RR32: case IR_OR_RR32:
        case IR_XOR_RR32: case IR_IMUL_RR32:
            is64 = false; uses_r2 = true; return true;
        case IR_SHL_CL64: case IR_SHR_CL64: case IR_SAR_CL64:
            is64 = true; uses_cl = true; return true;
        case IR_SHL_CL32: case IR_SHR_CL32: case IR_SAR_CL32:
            is64 = false; uses_cl = true; return true;
        case IR_ADD_RI64: case IR_SUB_RI64: case IR_AND_RI64: case IR_OR_RI64:
        case IR_XOR_RI64: case IR_SHL_I64:  case IR_SHR_I64:
        case IR_SAR_I64:  case IR_NEG64:    case IR_NOT64:
            is64 = true; return true;
        case IR_ADD_RI32: case IR_SUB_RI32: case IR_AND_RI32: case IR_OR_RI32:
        case IR_XOR_RI32: case IR_NEG32:    case IR_NOT32:
            is64 = false; return true;
        default: return false;
    }
}

__device__ __noinline__ void a64_emit_alu3(
    const IrOp& o, uint8_t xd, uint8_t xn, uint8_t xm, Arm64Asm& a)
{
    int32_t disp = (int32_t)(int64_t)o.imm;
    switch (o.op) {
        case IR_ADD_RR64:  a.add_rr(true, xd, xn, xm); break;
        case IR_SUB_RR64:  a.sub_rr(true, xd, xn, xm); break;
        case IR_AND_RR64:  a.and_rr(true, xd, xn, xm); break;
        case IR_OR_RR64:   a.orr_rr(true, xd, xn, xm); break;
        case IR_XOR_RR64:  a.eor_rr(true, xd, xn, xm); break;
        case IR_IMUL_RR64: a.mul(true, xd, xn, xm); break;
        case IR_ADD_RR32:  a.add_rr(false, xd, xn, xm); break;
        case IR_SUB_RR32:  a.sub_rr(false, xd, xn, xm); break;
        case IR_AND_RR32:  a.and_rr(false, xd, xn, xm); break;
        case IR_OR_RR32:   a.orr_rr(false, xd, xn, xm); break;
        case IR_XOR_RR32:  a.eor_rr(false, xd, xn, xm); break;
        case IR_IMUL_RR32: a.mul(false, xd, xn, xm); break;
        case IR_SHL_CL64:  a.lslv(true, xd, xn, xm); break;
        case IR_SHR_CL64:  a.lsrv(true, xd, xn, xm); break;
        case IR_SAR_CL64:  a.asrv(true, xd, xn, xm); break;
        case IR_SHL_CL32:  a.lslv(false, xd, xn, xm); break;
        case IR_SHR_CL32:  a.lsrv(false, xd, xn, xm); break;
        case IR_SAR_CL32:  a.asrv(false, xd, xn, xm); break;
        case IR_ADD_RI64:  a.add_any_imm(true, xd, xn, disp); break;
        case IR_SUB_RI64:  a.add_any_imm(true, xd, xn, -disp); break;
        case IR_AND_RI64:
            if (!emit_a64_logic_imm(a, 0x12000000u, true, xd, xn, (uint64_t)(int64_t)disp)) {
                a.mov_imm64(A64_IP0, (uint64_t)(int64_t)disp); a.and_rr(true, xd, xn, A64_IP0);
            }
            break;
        case IR_OR_RI64:
            if (!emit_a64_logic_imm(a, 0x32000000u, true, xd, xn, (uint64_t)(int64_t)disp)) {
                a.mov_imm64(A64_IP0, (uint64_t)(int64_t)disp); a.orr_rr(true, xd, xn, A64_IP0);
            }
            break;
        case IR_XOR_RI64:
            if (!emit_a64_logic_imm(a, 0x52000000u, true, xd, xn, (uint64_t)(int64_t)disp)) {
                a.mov_imm64(A64_IP0, (uint64_t)(int64_t)disp); a.eor_rr(true, xd, xn, A64_IP0);
            }
            break;
        case IR_ADD_RI32:  a.add_any_imm(false, xd, xn, disp); break;
        case IR_SUB_RI32:  a.add_any_imm(false, xd, xn, -disp); break;
        case IR_AND_RI32:
            if (!emit_a64_logic_imm(a, 0x12000000u, false, xd, xn, (uint32_t)disp)) {
                a.mov_imm32(A64_IP0, (uint32_t)disp); a.and_rr(false, xd, xn, A64_IP0);
            }
            break;
        case IR_OR_RI32:
            if (!emit_a64_logic_imm(a, 0x32000000u, false, xd, xn, (uint32_t)disp)) {
                a.mov_imm32(A64_IP0, (uint32_t)disp); a.orr_rr(false, xd, xn, A64_IP0);
            }
            break;
        case IR_XOR_RI32:
            if (!emit_a64_logic_imm(a, 0x52000000u, false, xd, xn, (uint32_t)disp)) {
                a.mov_imm32(A64_IP0, (uint32_t)disp); a.eor_rr(false, xd, xn, A64_IP0);
            }
            break;
        case IR_SHL_I64:   a.lsl_imm64(xd, xn, o.r2); break;
        case IR_SHR_I64:   a.lsr_imm64(xd, xn, o.r2); break;
        case IR_SAR_I64:   a.asr_imm64(xd, xn, o.r2); break;
        case IR_NEG64:     a.sub_rr(true, xd, A64_ZR, xn); break;
        case IR_NOT64:     a.mvn_rr(true, xd, xn); break;
        case IR_NEG32:     a.sub_rr(false, xd, A64_ZR, xn); break;
        case IR_NOT32:     a.mvn_rr(false, xd, xn); break;
        default: break;
    }
}

__device__ __noinline__ uint32_t try_emit_3addr_arm64(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* ops, Arm64Asm& a,
    uint32_t sp_fsz = 0u, const A64ExtRegs* ext = nullptr)
{
    const IrOp& o0 = ops[i];
    if ((o0.flags & 0x30u) != 0u) return 0u;

    auto next_reads_flags = [&](uint32_t after_idx) -> bool {
        while (after_idx < n && ops[after_idx].op == IR_NOP) after_idx++;
        if (after_idx >= n) return false;
        uint8_t nop = ops[after_idx].op;
        return (nop == IR_JCC || nop == IR_SETCC);
    };

    // Pattern 0a (Wave 10B): MOV tmp, src1; MOV RCX, src2; SHL/SHR/SAR_CL tmp [; MOV dst, tmp]
    if ((o0.op == IR_MOV_RR64 || o0.op == IR_MOV_RR32) && i + 2u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        const IrOp& o2 = ops[i + 2u];
        bool is64 = false, uses_r2 = false, uses_cl = false;
        if ((o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) && (o1.flags & 0x31u) == 0u &&
            (o1.r1 & 15u) == RCX && (o2.flags & 0x31u) == 0u &&
            a64_is_alu3_op(o2.op, is64, uses_r2, uses_cl) && uses_cl) {
            uint8_t tmp = o0.r1 & 15u, src1 = o0.r2 & 15u, src2 = o1.r2 & 15u;
            if (tmp != RCX && (o2.r1 & 15u) == tmp && (!is64 || o0.op == IR_MOV_RR64)) {
                uint8_t xn = x64_to_a64_reg(src1);
                uint8_t xm = (src2 == tmp) ? xn : x64_to_a64_reg(src2);
                if (xn != A64_SP && xm != A64_SP) {
                    if (i + 3u < c_e) {
                        const IrOp& o3 = ops[i + 3u];
                        bool mov_ok = (o3.op == IR_MOV_RR64) || (!is64 && o3.op == IR_MOV_RR32);
                        if (mov_ok && (o3.flags & 0x31u) == 0u && (o3.r2 & 15u) == tmp &&
                            !next_reads_flags(i + 4u) &&
                            a64_reg_dead_next(i + 4u, n, ops, RCX)) {
                            uint8_t dst = o3.r1 & 15u;
                            uint8_t xd = x64_to_a64_reg(dst);
                            if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 4u, n, ops, tmp))) {
                                a64_emit_alu3(o2, xd, xn, xm, a);
                                return 4u;
                            }
                        }
                    }
                    uint8_t xd = x64_to_a64_reg(tmp);
                    if (xd != A64_SP && !next_reads_flags(i + 3u) &&
                        a64_reg_dead_next(i + 3u, n, ops, RCX)) {
                        a64_emit_alu3(o2, xd, xn, xm, a);
                        return 3u;
                    }
                }
            }
        }
    }

    // Pattern 0b (Wave 10B): MOV RCX, src2; SHL/SHR/SAR_CL tmp [; MOV dst, tmp]
    if ((o0.op == IR_MOV_RR64 || o0.op == IR_MOV_RR32) && (o0.r1 & 15u) == RCX && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        bool is64 = false, uses_r2 = false, uses_cl = false;
        if ((o1.flags & 0x31u) == 0u && a64_is_alu3_op(o1.op, is64, uses_r2, uses_cl) && uses_cl) {
            uint8_t tmp = o1.r1 & 15u, src2 = o0.r2 & 15u;
            if (tmp != RCX) {
                uint8_t xn = x64_to_a64_reg(tmp);
                uint8_t xm = x64_to_a64_reg(src2);
                if (xn != A64_SP && xm != A64_SP) {
                    if (i + 2u < c_e) {
                        const IrOp& o2 = ops[i + 2u];
                        bool mov_ok = (o2.op == IR_MOV_RR64) || (!is64 && o2.op == IR_MOV_RR32);
                        if (mov_ok && (o2.flags & 0x31u) == 0u && (o2.r2 & 15u) == tmp &&
                            !next_reads_flags(i + 3u) &&
                            a64_reg_dead_next(i + 3u, n, ops, RCX)) {
                            uint8_t dst = o2.r1 & 15u;
                            uint8_t xd = x64_to_a64_reg(dst);
                            if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                                a64_emit_alu3(o1, xd, xn, xm, a);
                                return 3u;
                            }
                        }
                    }
                    if (!next_reads_flags(i + 2u) && a64_reg_dead_next(i + 2u, n, ops, RCX)) {
                        a64_emit_alu3(o1, xn, xn, xm, a);
                        return 2u;
                    }
                }
            }
        }
    }

    // Pattern A-ext2 (Wave 27/31): MOVSXD/SX/ZX tmp, src1; MOV_RR64 dst, tmp -> 1-insn extend
    // Wave 31: Also fuse 3-op MOVSXD_RR tmp, src1; NEG64/32 tmp; MOVSXD_RR/MOV_RR32 dst, tmp -> neg wdst, wsrc1 [; sxtw xdst, wdst]
    if ((o0.op == IR_MOVSXD_RR || o0.op == IR_MOVSX_RR8 || o0.op == IR_MOVZX_RR8 ||
         o0.op == IR_MOVSX_RR16 || o0.op == IR_MOVZX_RR16) && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u, src1 = o0.r2 & 15u;
        if (o0.op == IR_MOVSXD_RR && i + 2u < c_e &&
            (o1.op == IR_NEG64 || o1.op == IR_NEG32) && (o1.flags & 0x31u) == 0u &&
            (o1.r1 & 15u) == tmp) {
            const IrOp& o2 = ops[i + 2u];
            if ((o2.op == IR_MOVSXD_RR || o2.op == IR_MOV_RR32) && (o2.flags & 0x31u) == 0u &&
                (o2.r2 & 15u) == tmp && !next_reads_flags(i + 3u)) {
                uint8_t dst = o2.r1 & 15u;
                uint8_t xd = x64_to_a64_reg(dst), xs = x64_to_a64_reg(src1);
                if (xd != A64_SP && xs != A64_SP && (dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                    a.sub_rr(false, xd, A64_ZR, xs);
                    if (o2.op == IR_MOVSXD_RR && !a64_is_32bit_only_consumer(i + 3u, n, ops, dst)) {
                        a.sxtw64(xd, xd);
                    }
                    return 3u;
                }
            }
        }
        // Pattern B-sxtw-alu32 (Wave 37): MOVSXD_RR tmp, src1; ADD_RI64/SUB_RI64 tmp, imm; MOV_RR32 dst, tmp -> 1-insn add/sub wdst, wsrc1, #imm
        if (o0.op == IR_MOVSXD_RR && i + 2u < c_e &&
            (o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64) && (o1.flags & 0x31u) == 0u &&
            (o1.r1 & 15u) == tmp) {
            const IrOp& o2 = ops[i + 2u];
            if (o2.op == IR_MOV_RR32 && (o2.flags & 0x31u) == 0u &&
                (o2.r2 & 15u) == tmp && !next_reads_flags(i + 3u)) {
                uint8_t dst = o2.r1 & 15u;
                uint8_t xd = x64_to_a64_reg(dst), xs = x64_to_a64_reg(src1);
                int64_t delta = (o1.op == IR_SUB_RI64) ? -(int64_t)(int32_t)o1.imm : (int64_t)(int32_t)o1.imm;
                if (xd != A64_SP && xs != A64_SP && delta >= -0x7FFF0000LL && delta <= 0x7FFF0000LL &&
                    (dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                    a.add_any_imm(false, xd, xs, (int32_t)delta);
                    return 3u;
                }
            }
        }
        // Pattern A-sxd-mov3 (Wave 38): MOVSXD_RR a, src1; MOVSXD_RR/MOV_RR b, src2; 32-bit CMP/TEST/ALU (a,b) [; MOV/MOVSXD]
        if (o0.op == IR_MOVSXD_RR && i + 2u < c_e &&
            (o1.op == IR_MOVSXD_RR || o1.op == IR_MOV_RR32 || o1.op == IR_MOV_RR64) &&
            (o1.flags & 0x31u) == 0u) {
            uint8_t b = o1.r1 & 15u, src2 = o1.r2 & 15u;
            const IrOp& o2 = ops[i + 2u];
            if (b != tmp && src2 != tmp && (o2.flags & 0x31u) == 0u) {
                uint8_t r1 = o2.r1 & 15u, r2 = o2.r2 & 15u;
                bool pair_ab = (r1 == tmp && r2 == b);
                bool pair_ba = (r1 == b && r2 == tmp);
                if (pair_ab || pair_ba) {
                    uint8_t s_lhs = pair_ab ? src1 : src2;
                    uint8_t s_rhs = pair_ab ? src2 : src1;
                    uint8_t xl = x64_to_a64_reg(s_lhs), xr = x64_to_a64_reg(s_rhs);
                    if (xl != A64_SP && xr != A64_SP) {
                        if ((o2.op == IR_CMP_RR32 || o2.op == IR_TEST_RR32) &&
                            a64_reg_dead_next(i + 3u, n, ops, tmp) &&
                            a64_reg_dead_next(i + 3u, n, ops, b)) {
                            if (o2.op == IR_CMP_RR32) a.subs_rr(false, A64_ZR, xl, xr);
                            else                      a.ands_rr(false, A64_ZR, xl, xr);
                            return 3u;
                        }
                        bool is64 = false, uses_r2 = false, uses_cl = false;
                        if (a64_is_alu3_op(o2.op, is64, uses_r2, uses_cl) && uses_r2 && !is64) {
                            if (i + 3u < c_e && !next_reads_flags(i + 4u)) {
                                const IrOp& o3 = ops[i + 3u];
                                bool o3_mov = (o3.op == IR_MOV_RR64 || o3.op == IR_MOV_RR32);
                                bool o3_sxd = (o3.op == IR_MOVSXD_RR);
                                if ((o3_mov || o3_sxd) && (o3.flags & 0x31u) == 0u && (o3.r2 & 15u) == r1) {
                                    uint8_t dst = o3.r1 & 15u, xd = x64_to_a64_reg(dst);
                                    if (xd != A64_SP &&
                                        (dst == r1 || a64_reg_dead_next(i + 4u, n, ops, r1)) &&
                                        (dst == r2 || a64_reg_dead_next(i + 4u, n, ops, r2))) {
                                        a64_emit_alu3(o2, xd, xl, xr, a);
                                        if (o3_sxd && !a64_is_32bit_only_consumer(i + 4u, n, ops, dst)) {
                                            a.sxtw64(xd, xd);
                                        }
                                        return 4u;
                                    }
                                }
                            }
                            uint8_t xd = x64_to_a64_reg(r1);
                            if (xd != A64_SP && !next_reads_flags(i + 3u) &&
                                a64_reg_dead_next(i + 3u, n, ops, r2)) {
                                a64_emit_alu3(o2, xd, xl, xr, a);
                                return 3u;
                            }
                        }
                    }
                }
            }
        }
        // Pattern A-sxd-alu32 (Wave 38): MOVSXD_RR tmp, src1; 32-bit CMP/TEST/ALU on tmp -> direct 32-bit op on src1
        if (o0.op == IR_MOVSXD_RR && (o1.flags & 0x31u) == 0u) {
            uint8_t xs = x64_to_a64_reg(src1);
            if (xs != A64_SP) {
                if ((o1.op == IR_CMP_RR32 || o1.op == IR_TEST_RR32) &&
                    ((o1.r1 & 15u) == tmp || (o1.r2 & 15u) == tmp) &&
                    a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                    uint8_t xr1 = ((o1.r1 & 15u) == tmp) ? xs : x64_to_a64_reg(o1.r1);
                    uint8_t xr2 = ((o1.r2 & 15u) == tmp) ? xs : x64_to_a64_reg(o1.r2);
                    if (xr1 != A64_SP && xr2 != A64_SP) {
                        if (o1.op == IR_CMP_RR32) a.subs_rr(false, A64_ZR, xr1, xr2);
                        else                      a.ands_rr(false, A64_ZR, xr1, xr2);
                        return 2u;
                    }
                }
                if (o1.op == IR_CMP_RI32 && (o1.r1 & 15u) == tmp && a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                    int64_t sd = (int64_t)(int32_t)o1.imm;
                    if (sd >= 0 && sd < 4096) { a.subs_imm(false, A64_ZR, xs, (uint32_t)sd); return 2u; }
                    if (sd < 0 && sd > -4096) { a.adds_imm(false, A64_ZR, xs, (uint32_t)(-sd)); return 2u; }
                }
                bool is64 = false, uses_r2 = false, uses_cl = false;
                if (a64_is_alu3_op(o1.op, is64, uses_r2, uses_cl) && !is64 && !next_reads_flags(i + 2u)) {
                    if ((o1.r1 & 15u) == tmp) {
                        uint8_t xd = x64_to_a64_reg(tmp);
                        uint8_t xm = uses_r2 ? (((o1.r2 & 15u) == tmp) ? xs : x64_to_a64_reg(o1.r2))
                                             : (uses_cl ? ((RCX == tmp) ? xs : x64_to_a64_reg(RCX)) : 0u);
                        if (xd != A64_SP && ((!uses_r2 && !uses_cl) || xm != A64_SP)) {
                            a64_emit_alu3(o1, xd, xs, xm, a);
                            return 2u;
                        }
                    } else if (uses_r2 && (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp &&
                               a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                        uint8_t xd = x64_to_a64_reg(o1.r1);
                        if (xd != A64_SP) {
                            a64_emit_alu3(o1, xd, xd, xs, a);
                            return 2u;
                        }
                    }
                }
            }
        }
        if ((o1.op == IR_MOV_RR64 ||
             (o1.op == IR_MOV_RR32 && (o0.op == IR_MOVSXD_RR || o0.op == IR_MOVZX_RR8 || o0.op == IR_MOVZX_RR16))) &&
            (o1.flags & 0x31u) == 0u && (o1.r2 & 15u) == tmp) {
            uint8_t dst = o1.r1 & 15u;
            uint8_t xd = x64_to_a64_reg(dst), xs = x64_to_a64_reg(src1);
            // Wave 41 4-op: EXT tmp, src1; MOV dst, tmp; TEST/CMP tmp, 0; JCC E/NE -> ext xdst, xsrc1; cbz/cbnz xdst, tgt
            if (xd != A64_SP && xs != A64_SP && dst != tmp && i + 3u < c_e &&
                (ops[i + 2u].flags & 0x31u) == 0u && (ops[i + 3u].flags & 0x31u) == 0u &&
                ops[i + 3u].op == IR_JCC && (ops[i + 3u].r1 == 0x4u || ops[i + 3u].r1 == 0x5u)) {
                const IrOp& o2 = ops[i + 2u];
                uint32_t tgt = (uint32_t)ops[i + 3u].imm;
                uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
                bool c64 = (o1.op == IR_MOV_RR64) &&
                           ((o2.op == IR_TEST_RR64 && (o2.r1 & 15u) == tmp && (o2.r2 & 15u) == tmp) ||
                            (o2.op == IR_CMP_RI64 && (o2.r1 & 15u) == tmp && o2.imm == 0ULL));
                bool c32 = (o2.op == IR_TEST_RR32 && (o2.r1 & 15u) == tmp && (o2.r2 & 15u) == tmp) ||
                           (o2.op == IR_CMP_RI32 && (o2.r1 & 15u) == tmp && o2.imm == 0ULL);
                if ((c64 || c32) && dist <= 32000u && !next_reads_flags(i + 4u) &&
                    a64_reg_dead_next(i + 4u, n, ops, tmp) &&
                    tgt < n && a64_reg_dead_next(tgt, n, ops, tmp)) {
                    if      (o0.op == IR_MOVSXD_RR)  { if (o1.op == IR_MOV_RR32) a.mov_rr(false, xd, xs); else a.sxtw64(xd, xs); }
                    else if (o0.op == IR_MOVSX_RR8)  a.sxtb64(xd, xs);
                    else if (o0.op == IR_MOVZX_RR8)  a.uxtb32(xd, xs);
                    else if (o0.op == IR_MOVSX_RR16) a.sxth64(xd, xs);
                    else                             a.uxth32(xd, xs);
                    if (ops[i + 3u].r1 == 0x4u) a.cbz(c64, xd, 0);
                    else                        a.cbnz(c64, xd, 0);
                    return 4u;
                }
            }
            if (xd != A64_SP && xs != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                if      (o0.op == IR_MOVSXD_RR)  { if (o1.op == IR_MOV_RR32) a.mov_rr(false, xd, xs); else a.sxtw64(xd, xs); }
                else if (o0.op == IR_MOVSX_RR8)  a.sxtb64(xd, xs);
                else if (o0.op == IR_MOVZX_RR8)  a.uxtb32(xd, xs);
                else if (o0.op == IR_MOVSX_RR16) a.sxth64(xd, xs);
                else                             a.uxth32(xd, xs);
                return 2u;
            }
        }
    }
    // Pattern A: MOV_RR64/32 tmp, src1; ALU/MOV/CMP/MEM using tmp [; MOV_RR64/32 dst, tmp]
    if ((o0.op == IR_MOV_RR64 || o0.op == IR_MOV_RR32) && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u, src1 = o0.r2 & 15u;
        // Pattern A-mov3 (Wave 37/38): MOV_RR a, src1; MOV_RR/MOVSXD_RR b, src2; ALU/CMP/TEST a, b [; MOV_RR/MOVSXD d, lhs]
        if (i + 2u < c_e && (o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32 || o1.op == IR_MOVSXD_RR) && (o1.flags & 0x31u) == 0u) {
            uint8_t b = o1.r1 & 15u, src2 = o1.r2 & 15u;
            const IrOp& o2 = ops[i + 2u];
            if (b != tmp && src2 != tmp && (o2.flags & 0x31u) == 0u) {
                uint8_t r1 = o2.r1 & 15u, r2 = o2.r2 & 15u;
                bool pair_ab = (r1 == tmp && r2 == b);
                bool pair_ba = (r1 == b && r2 == tmp);
                if (pair_ab || pair_ba) {
                    uint8_t s_lhs = pair_ab ? src1 : src2;
                    uint8_t s_rhs = pair_ab ? src2 : src1;
                    bool lhs64 = pair_ab ? (o0.op == IR_MOV_RR64) : (o1.op == IR_MOV_RR64);
                    bool rhs64 = pair_ab ? (o1.op == IR_MOV_RR64) : (o0.op == IR_MOV_RR64);
                    uint8_t xl = x64_to_a64_reg(s_lhs), xr = x64_to_a64_reg(s_rhs);
                    if (xl != A64_SP && xr != A64_SP) {
                        if (o2.op == IR_CMP_RR64 || o2.op == IR_CMP_RR32 ||
                            o2.op == IR_TEST_RR64 || o2.op == IR_TEST_RR32) {
                            bool op64 = (o2.op == IR_CMP_RR64 || o2.op == IR_TEST_RR64);
                            if ((!op64 || (lhs64 && rhs64)) &&
                                a64_reg_dead_next(i + 3u, n, ops, tmp) &&
                                a64_reg_dead_next(i + 3u, n, ops, b)) {
                                if (o2.op == IR_CMP_RR64 || o2.op == IR_CMP_RR32) a.subs_rr(op64, A64_ZR, xl, xr);
                                else                                              a.ands_rr(op64, A64_ZR, xl, xr);
                                return 3u;
                            }
                        }
                        bool is64 = false, uses_r2 = false, uses_cl = false;
                        if (a64_is_alu3_op(o2.op, is64, uses_r2, uses_cl) && uses_r2 &&
                            (!is64 || (lhs64 && rhs64))) {
                            // Optional 4th op: MOV_RR dst, r1 or MOVSXD_RR dst, r1 (for 32-bit ALU)
                            if (i + 3u < c_e && !next_reads_flags(i + 4u)) {
                                const IrOp& o3 = ops[i + 3u];
                                bool o3_mov = (o3.op == IR_MOV_RR64 || (!is64 && o3.op == IR_MOV_RR32));
                                bool o3_sxd = (!is64 && o3.op == IR_MOVSXD_RR);
                                if ((o3_mov || o3_sxd) && (o3.flags & 0x31u) == 0u && (o3.r2 & 15u) == r1) {
                                    uint8_t dst = o3.r1 & 15u, xd = x64_to_a64_reg(dst);
                                    if (xd != A64_SP &&
                                        (dst == r1 || a64_reg_dead_next(i + 4u, n, ops, r1)) &&
                                        (dst == r2 || a64_reg_dead_next(i + 4u, n, ops, r2))) {
                                        a64_emit_alu3(o2, xd, xl, xr, a);
                                        if (o3_sxd && !a64_is_32bit_only_consumer(i + 4u, n, ops, dst)) {
                                            a.sxtw64(xd, xd);
                                        }
                                        return 4u;
                                    }
                                }
                            }
                            uint8_t xd = x64_to_a64_reg(r1);
                            if (xd != A64_SP && !next_reads_flags(i + 3u) &&
                                a64_reg_dead_next(i + 3u, n, ops, r2)) {
                                a64_emit_alu3(o2, xd, xl, xr, a);
                                return 3u;
                            }
                        }
                    }
                }
            }
        }
        // Pattern A-mov2 (Wave 35): MOV_RR64/32 tmp, src1; MOV_RR64/32 dst, tmp -> mov dst, src1
        if ((o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) && (o1.flags & 0x31u) == 0u &&
            (o1.r2 & 15u) == tmp && (o1.op == IR_MOV_RR32 || o0.op == IR_MOV_RR64)) {
            uint8_t dst = o1.r1 & 15u;
            uint8_t xd = x64_to_a64_reg(dst), xs = x64_to_a64_reg(src1);
            if (xd != A64_SP && xs != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                bool is64_m = (o1.op == IR_MOV_RR64);
                if (!(is64_m && xd == xs)) a.mov_rr(is64_m, xd, xs);
                return 2u;
            }
        }
        // Pattern A-cmp (Wave 35): MOV_RR64/32 tmp, src1; CMP_RR/TEST_RR/CMP_RI using tmp -> direct cmp/tst on src1
        if ((o1.flags & 0x31u) == 0u &&
            (o1.op == IR_CMP_RR64 || o1.op == IR_CMP_RR32 || o1.op == IR_TEST_RR64 || o1.op == IR_TEST_RR32)) {
            bool op64 = (o1.op == IR_CMP_RR64 || o1.op == IR_TEST_RR64);
            if ((!op64 || o0.op == IR_MOV_RR64) && ((o1.r1 & 15u) == tmp || (o1.r2 & 15u) == tmp) &&
                a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                uint8_t xr1 = ((o1.r1 & 15u) == tmp) ? x64_to_a64_reg(src1) : x64_to_a64_reg(o1.r1);
                uint8_t xr2 = ((o1.r2 & 15u) == tmp) ? x64_to_a64_reg(src1) : x64_to_a64_reg(o1.r2);
                if (xr1 != A64_SP && xr2 != A64_SP) {
                    if (o1.op == IR_CMP_RR64 || o1.op == IR_CMP_RR32) a.subs_rr(op64, A64_ZR, xr1, xr2);
                    else                                              a.ands_rr(op64, A64_ZR, xr1, xr2);
                    return 2u;
                }
            }
        }
        if ((o1.flags & 0x31u) == 0u && (o1.op == IR_CMP_RI64 || o1.op == IR_CMP_RI32) &&
            (o1.r1 & 15u) == tmp && (o1.op == IR_CMP_RI32 || o0.op == IR_MOV_RR64) &&
            a64_reg_dead_next(i + 2u, n, ops, tmp)) {
            uint8_t xs = x64_to_a64_reg(src1);
            int64_t sd = (int64_t)(int32_t)o1.imm;
            if (xs != A64_SP) {
                if (sd >= 0 && sd < 4096) { a.subs_imm(o1.op == IR_CMP_RI64, A64_ZR, xs, (uint32_t)sd); return 2u; }
                if (sd < 0 && sd > -4096) { a.adds_imm(o1.op == IR_CMP_RI64, A64_ZR, xs, (uint32_t)(-sd)); return 2u; }
            }
        }
        // Pattern A-mem (Wave 35): MOV_RR64 tmp, src1; LOAD/STORE [tmp + disp] -> direct ldr/str [src1, disp]
        if (o0.op == IR_MOV_RR64 && (o1.flags & 0x31u) == 0u && src1 != RSP && src1 != RBP) {
            uint8_t xs = x64_to_a64_reg(src1);
            int32_t d1 = (int32_t)(int64_t)o1.imm;
            if (xs != A64_SP && (o1.r2 & 15u) == tmp &&
                (o1.op == IR_MOV_RM64 || o1.op == IR_MOV_RM32 || o1.op == IR_MOVSXD_RM ||
                 o1.op == IR_MOVZX_RM16 || o1.op == IR_MOVSX_RM16 ||
                 o1.op == IR_MOVZX_RM8 || o1.op == IR_MOVSX_RM8)) {
                uint8_t dst = o1.r1 & 15u, xd = x64_to_a64_reg(dst);
                if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                    if      (o1.op == IR_MOV_RM64)   a.ldr64(xd, xs, d1);
                    else if (o1.op == IR_MOV_RM32)   a.ldr32(xd, xs, d1);
                    else if (o1.op == IR_MOVSXD_RM)  a.ldrsw(xd, xs, d1);
                    else if (o1.op == IR_MOVZX_RM16) a.ldrh(xd, xs, d1);
                    else if (o1.op == IR_MOVSX_RM16) a.ldrsh64(xd, xs, d1);
                    else if (o1.op == IR_MOVZX_RM8)  a.ldrb(xd, xs, d1);
                    else                             a.ldrsb64(xd, xs, d1);
                    return 2u;
                }
            }
            if (xs != A64_SP && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) != tmp &&
                (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 || o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
                a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                uint8_t xv = x64_to_a64_reg(o1.r2);
                if (xv != A64_SP) {
                    if      (o1.op == IR_MOV_MR64) a.str64(xv, xs, d1);
                    else if (o1.op == IR_MOV_MR32) a.str32(xv, xs, d1);
                    else if (o1.op == IR_MOV_MR16) a.strh(xv, xs, d1);
                    else                           a.strb(xv, xs, d1);
                    return 2u;
                }
            }
            // Wave 43: MOV_RR64 tmp, src1; FP scalar load/store [tmp + disp] -> ldr/str d/s, [src1, disp]
            if (xs != A64_SP && ((o1.op == IR_MOVSD_XM || o1.op == IR_MOVSS_XM) && (o1.r2 & 15u) == tmp ||
                                 (o1.op == IR_MOVSD_MX || o1.op == IR_MOVSS_MX) && (o1.r1 & 15u) == tmp) &&
                a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                if      (o1.op == IR_MOVSD_XM) a.ldr_d(o1.r1 & 15u, xs, d1);
                else if (o1.op == IR_MOVSS_XM) a.ldr_s(o1.r1 & 15u, xs, d1);
                else if (o1.op == IR_MOVSD_MX) a.str_d(o1.r2 & 15u, xs, d1);
                else                           a.str_s(o1.r2 & 15u, xs, d1);
                return 2u;
            }
            // Wave 41 3-op: MOV_RR64 tmp, src1; MOV_RI32/64 ztmp, 0; MOV_MR [tmp+disp], ztmp -> 1-insn str xzr/wzr, [src1, disp]
            if (xs != A64_SP && i + 2u < c_e &&
                (o1.op == IR_MOV_RI32 || o1.op == IR_MOV_RI64) && o1.imm == 0ULL &&
                (o1.r1 & 15u) != tmp) {
                uint8_t ztmp = o1.r1 & 15u;
                const IrOp& o2 = ops[i + 2u];
                if ((o2.flags & 0x31u) == 0u &&
                    (o2.op == IR_MOV_MR64 || o2.op == IR_MOV_MR32 || o2.op == IR_MOV_MR16 || o2.op == IR_MOV_MR8) &&
                    (o2.r1 & 15u) == tmp && (o2.r2 & 15u) == ztmp &&
                    a64_reg_dead_next(i + 3u, n, ops, tmp) &&
                    a64_reg_dead_next(i + 3u, n, ops, ztmp)) {
                    int32_t d2 = (int32_t)(int64_t)o2.imm;
                    if      (o2.op == IR_MOV_MR64) a.str64(A64_ZR, xs, d2);
                    else if (o2.op == IR_MOV_MR32) a.str32(A64_ZR, xs, d2);
                    else if (o2.op == IR_MOV_MR16) a.strh(A64_ZR, xs, d2);
                    else                           a.strb(A64_ZR, xs, d2);
                    return 3u;
                }
            }
        }
        // Pattern A-storeval (Wave 35): MOV_RR64/32 tmp, src1; STORE [base + disp], tmp -> direct str [base, disp], src1
        if ((o1.flags & 0x31u) == 0u &&
            (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 || o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
            (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp &&
            (o1.op != IR_MOV_MR64 || o0.op == IR_MOV_RR64) &&
            a64_reg_dead_next(i + 2u, n, ops, tmp)) {
            uint8_t base = o1.r1 & 15u, xb = x64_to_a64_reg(base), xs = x64_to_a64_reg(src1);
            int32_t d1 = (int32_t)(int64_t)o1.imm;
            bool is_ext_dst = (ext && base == RBP && d1 < 0 && ext->find(d1) >= 0);
            if (xs != A64_SP && !is_ext_dst) {
                uint8_t mb = xb; int32_t mo = d1;
                if (sp_fsz > 0u && xb == A64_FP && d1 < -256) {
                    int32_t soff = (int32_t)sp_fsz + d1;
                    if (soff >= 0) { mb = A64_SP; mo = soff; }
                }
                if      (o1.op == IR_MOV_MR64) a.str64(xs, mb, mo);
                else if (o1.op == IR_MOV_MR32) a.str32(xs, mb, mo);
                else if (o1.op == IR_MOV_MR16) a.strh(xs, mb, mo);
                else                           a.strb(xs, mb, mo);
                return 2u;
            }
        }
        // Pattern A-lea (Wave 12A): MOV_RR64 tmp, src1; IR_LEA dst, [tmp + disp] -> add_any_imm xdst, xsrc1, disp
        if (o0.op == IR_MOV_RR64 && o1.op == IR_LEA && (o1.flags & 0x31u) == 0u &&
            (o1.r2 & 15u) == tmp) {
            uint8_t dst = o1.r1 & 15u;
            uint8_t xd = x64_to_a64_reg(dst), xs = x64_to_a64_reg(src1);
            if (xd != A64_SP && xs != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                a.add_any_imm(true, xd, xs, (int32_t)(int64_t)o1.imm);
                return 2u;
            }
        }
        // Pattern A-ext (Wave 12A): MOV_RR64/32 tmp, src1; MOVSXD/SX/ZX dst, tmp -> sxtw/sxtb/sxth/uxtb/uxth xdst, xsrc1
        if ((o1.flags & 0x31u) == 0u && (o1.r2 & 15u) == tmp &&
            (o1.op == IR_MOVSXD_RR || o1.op == IR_MOVSX_RR8 || o1.op == IR_MOVZX_RR8 ||
             o1.op == IR_MOVSX_RR16 || o1.op == IR_MOVZX_RR16)) {
            uint8_t dst = o1.r1 & 15u;
            uint8_t xd = x64_to_a64_reg(dst), xs = x64_to_a64_reg(src1);
            if (xd != A64_SP && xs != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                if (o1.op == IR_MOVSXD_RR) {
                    if (a64_is_32bit_only_consumer(i + 2u, n, ops, dst)) { if (xd != xs) a.mov_rr(false, xd, xs); }
                    else a.sxtw64(xd, xs);
                } else if (o1.op == IR_MOVSX_RR8)  a.sxtb64(xd, xs);
                else if   (o1.op == IR_MOVZX_RR8)  a.uxtb32(xd, xs);
                else if   (o1.op == IR_MOVSX_RR16) a.sxth64(xd, xs);
                else                               a.uxth32(xd, xs);
                return 2u;
            }
        }
        // Wave 40: MOV_RR32 tmp, src1; SHR_I64 tmp, sh (1..31) [; MOV_RR64/32 dst, tmp] -> 1-insn lsr wdst, wsrc1, #sh
        if (o0.op == IR_MOV_RR32 && o1.op == IR_SHR_I64 && (o1.flags & 0x31u) == 0u &&
            (o1.r1 & 15u) == tmp && o1.r2 >= 1u && o1.r2 <= 31u) {
            uint8_t xs = x64_to_a64_reg(src1);
            if (xs != A64_SP) {
                if (i + 2u < c_e && !next_reads_flags(i + 3u)) {
                    const IrOp& o2 = ops[i + 2u];
                    if ((o2.op == IR_MOV_RR64 || o2.op == IR_MOV_RR32) && (o2.flags & 0x31u) == 0u &&
                        (o2.r2 & 15u) == tmp) {
                        uint8_t dst = o2.r1 & 15u, xd = x64_to_a64_reg(dst);
                        if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                            a.lsr_imm32(xd, xs, o1.r2);
                            return 3u;
                        }
                    }
                }
                uint8_t xd = x64_to_a64_reg(tmp);
                if (xd != A64_SP && !next_reads_flags(i + 2u)) {
                    a.lsr_imm32(xd, xs, o1.r2);
                    return 2u;
                }
            }
        }
        bool is64 = false, uses_r2 = false, uses_cl = false;
        if ((o1.flags & 0x31u) == 0u && a64_is_alu3_op(o1.op, is64, uses_r2, uses_cl)) {
            if ((o1.r1 & 15u) == tmp && (!is64 || o0.op == IR_MOV_RR64)) {
                uint8_t xn = x64_to_a64_reg(src1);
                uint8_t xm = 0u;
                if (uses_r2) {
                    uint8_t src2 = o1.r2 & 15u;
                    xm = (src2 == tmp) ? xn : x64_to_a64_reg(src2);
                } else if (uses_cl) {
                    xm = (RCX == tmp) ? xn : x64_to_a64_reg(RCX);
                }
                if (xn != A64_SP && (!uses_r2 && !uses_cl || xm != A64_SP)) {
                    // Check 3-op: MOV tmp, src1; ALU tmp, ...; MOV dst, tmp
                    if (i + 2u < c_e) {
                        const IrOp& o2 = ops[i + 2u];
                        bool mov_ok = (o2.op == IR_MOV_RR64) || (!is64 && o2.op == IR_MOV_RR32);
                        if (mov_ok && (o2.flags & 0x31u) == 0u && (o2.r2 & 15u) == tmp &&
                            !next_reads_flags(i + 3u)) {
                            uint8_t dst = o2.r1 & 15u;
                            uint8_t xd = x64_to_a64_reg(dst);
                            if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                                a64_emit_alu3(o1, xd, xn, xm, a);
                                return 3u;
                            }
                        }
                    }
                    // 2-op: MOV tmp, src1; ALU tmp, ...
                    uint8_t xd = x64_to_a64_reg(tmp);
                    if (xd != A64_SP && !next_reads_flags(i + 2u)) {
                        a64_emit_alu3(o1, xd, xn, xm, a);
                        return 2u;
                    }
                }
            } else if (uses_r2 && (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp &&
                       (!is64 || o0.op == IR_MOV_RR64)) {
                // Wave 31: MOV tmp, src2; ALU_RR dst, tmp -> 1-insn ALU dst, dst, src2 (when tmp is dead)
                uint8_t dst1 = o1.r1 & 15u;
                uint8_t xn = x64_to_a64_reg(dst1), xm = x64_to_a64_reg(src1);
                if (xn != A64_SP && xm != A64_SP) {
                    if (i + 2u < c_e) {
                        const IrOp& o2 = ops[i + 2u];
                        bool mov_ok = (o2.op == IR_MOV_RR64) || (!is64 && o2.op == IR_MOV_RR32);
                        if (mov_ok && (o2.flags & 0x31u) == 0u && (o2.r2 & 15u) == dst1 &&
                            !next_reads_flags(i + 3u)) {
                            uint8_t dst2 = o2.r1 & 15u;
                            uint8_t xd = x64_to_a64_reg(dst2);
                            if (xd != A64_SP &&
                                (dst2 == dst1 || a64_reg_dead_next(i + 3u, n, ops, dst1)) &&
                                (dst2 == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                                a64_emit_alu3(o1, xd, xn, xm, a);
                                return 3u;
                            }
                        }
                    }
                    if (!next_reads_flags(i + 2u) && a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                        a64_emit_alu3(o1, xn, xn, xm, a);
                        return 2u;
                    }
                }
            }
        }
    }

    // Pattern C-ldzx-uxtb/sxt (Wave 37/39/40): MOVZX/SX_RM8/16 tmp, [base+disp]; MOVZX/SX_RR8/16 dst, tmp -> 1-insn ldrb/ldrh/ldrsb64/ldrsh64
    if ((o0.op == IR_MOVZX_RM8 || o0.op == IR_MOVZX_RM16 || o0.op == IR_MOVSX_RM8 || o0.op == IR_MOVSX_RM16) && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u, base = o0.r2 & 15u;
        int32_t d0 = (int32_t)(int64_t)o0.imm;
        bool is_ext_src = (ext && base == RBP && d0 < 0 && ext->find(d0) >= 0);
        bool is8 = (o0.op == IR_MOVZX_RM8 || o0.op == IR_MOVSX_RM8);
        bool is_sx = (is8 && o1.op == IR_MOVSX_RR8) || (!is8 && o1.op == IR_MOVSX_RR16);
        bool is_zx = (o0.op == IR_MOVZX_RM8 && (o1.op == IR_MOVZX_RR8 || o1.op == IR_MOVZX_RR16)) ||
                     (o0.op == IR_MOVSX_RM8 && o1.op == IR_MOVZX_RR8) ||
                     (!is8 && o1.op == IR_MOVZX_RR16);
        if (!is_ext_src && (is_zx || is_sx) && (o1.flags & 0x31u) == 0u && (o1.r2 & 15u) == tmp) {
            uint8_t dst = o1.r1 & 15u;
            uint8_t xd = x64_to_a64_reg(dst), xb = x64_to_a64_reg(base);
            if (xd != A64_SP && xb != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                uint8_t mb = xb; int32_t mo = d0;
                if (sp_fsz > 0u && xb == A64_FP && d0 < -256) {
                    int32_t soff = (int32_t)sp_fsz + d0;
                    if (soff >= 0) { mb = A64_SP; mo = soff; }
                }
                if (is_sx) {
                    if (is8) a.ldrsb64(xd, mb, mo);
                    else     a.ldrsh64(xd, mb, mo);
                } else {
                    if (is8) a.ldrb(xd, mb, mo);
                    else     a.ldrh(xd, mb, mo);
                }
                return 2u;
            }
        }
    }

    // Pattern B-lea-imm-store (Wave 42): LEA ptr, [src + d1]; MOV_RI val, imm; MOV_MR [ptr + d2], val
    if (o0.op == IR_LEA && i + 2u < c_e && (ops[i + 1u].flags & 0x31u) == 0u && (ops[i + 2u].flags & 0x31u) == 0u) {
        uint8_t ptr = o0.r1 & 15u, src1 = o0.r2 & 15u;
        const IrOp& o1 = ops[i + 1u];
        const IrOp& o2 = ops[i + 2u];
        if (src1 != RSP && src1 != RBP && ptr != src1 &&
            (o1.op == IR_MOV_RI32 || o1.op == IR_MOV_RI64) && (o1.r1 & 15u) != ptr &&
            (o2.op == IR_MOV_MR64 || o2.op == IR_MOV_MR32 || o2.op == IR_MOV_MR16 || o2.op == IR_MOV_MR8) &&
            (o2.r1 & 15u) == ptr && (o2.r2 & 15u) == (o1.r1 & 15u) &&
            a64_reg_dead_next(i + 3u, n, ops, ptr)) {
            uint8_t val_r = o1.r1 & 15u;
            uint8_t xs = x64_to_a64_reg(src1), xv = x64_to_a64_reg(val_r);
            int64_t tot64 = (int64_t)(int32_t)o0.imm + (int64_t)(int32_t)o2.imm;
            int sh = (o2.op == IR_MOV_MR64) ? 3 : ((o2.op == IR_MOV_MR32) ? 2 : ((o2.op == IR_MOV_MR16) ? 1 : 0));
            uint32_t sc = 1u << sh;
            bool fits = (tot64 >= -256 && tot64 <= 255) ||
                        (tot64 >= 0 && tot64 <= 32760 && ((uint32_t)tot64 & (sc - 1u)) == 0u && ((uint32_t)tot64 >> sh) < 4096u);
            if (fits && xs != A64_SP && xv != A64_SP) {
                int32_t tot = (int32_t)tot64;
                if (o1.imm == 0ULL && a64_reg_dead_next(i + 3u, n, ops, val_r)) {
                    if      (o2.op == IR_MOV_MR64) a.str64(A64_ZR, xs, tot);
                    else if (o2.op == IR_MOV_MR32) a.str32(A64_ZR, xs, tot);
                    else if (o2.op == IR_MOV_MR16) a.strh(A64_ZR, xs, tot);
                    else                           a.strb(A64_ZR, xs, tot);
                    return 3u;
                } else if (val_r != src1) {
                    if (o1.op == IR_MOV_RI64) a.mov_imm64(xv, o1.imm);
                    else                      a.mov_imm32(xv, (uint32_t)o1.imm);
                    if      (o2.op == IR_MOV_MR64) a.str64(xv, xs, tot);
                    else if (o2.op == IR_MOV_MR32) a.str32(xv, xs, tot);
                    else if (o2.op == IR_MOV_MR16) a.strh(xv, xs, tot);
                    else                           a.strb(xv, xs, tot);
                    return 3u;
                }
            }
        }
    }

    // Pattern C-zero-store (Wave 39/40): MOV_RI32/64 tmp, 0; [ext_load64 base, xe;] MOV_MR64/32/16/8 [base+disp], tmp -> 1-insn str xzr/wzr
    if ((o0.op == IR_MOV_RI32 || o0.op == IR_MOV_RI64) && o0.imm == 0ULL && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u;
        if (ext && i + 2u < c_e && o1.op == IR_MOV_RM64 && (o1.flags & 0x31u) == 0u &&
            (o1.r2 & 15u) == RBP && (int32_t)(int64_t)o1.imm < 0 && (o1.r1 & 15u) != tmp) {
            int ei = ext->find((int32_t)(int64_t)o1.imm);
            if (ei >= 0 && (ext->kind[ei] == 1u || ext->kind[ei] == 2u || ext->kind[ei] == 11u)) {
                uint8_t btmp = o1.r1 & 15u;
                uint8_t xe = ext->a64_reg[ei];
                const IrOp& o2 = ops[i + 2u];
                if ((o2.flags & 0x31u) == 0u &&
                    (o2.op == IR_MOV_MR64 || o2.op == IR_MOV_MR32 || o2.op == IR_MOV_MR16 || o2.op == IR_MOV_MR8) &&
                    (o2.r1 & 15u) == btmp && (o2.r2 & 15u) == tmp &&
                    a64_reg_dead_next(i + 3u, n, ops, tmp) &&
                    a64_reg_dead_next(i + 3u, n, ops, btmp)) {
                    int32_t d2 = (int32_t)(int64_t)o2.imm;
                    if      (o2.op == IR_MOV_MR64) a.str64(A64_ZR, xe, d2);
                    else if (o2.op == IR_MOV_MR32) a.str32(A64_ZR, xe, d2);
                    else if (o2.op == IR_MOV_MR16) a.strh(A64_ZR, xe, d2);
                    else                           a.strb(A64_ZR, xe, d2);
                    return 3u;
                }
            }
        }
        if ((o1.flags & 0x31u) == 0u &&
            (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 || o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
            (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp &&
            a64_reg_dead_next(i + 2u, n, ops, tmp)) {
            uint8_t base = o1.r1 & 15u;
            int32_t d1 = (int32_t)(int64_t)o1.imm;
            bool is_ext_dst = (ext && base == RBP && d1 < 0 && ext->find(d1) >= 0);
            if (!is_ext_dst) {
                uint8_t mb = x64_to_a64_reg(base); int32_t mo = d1;
                if (sp_fsz > 0u && mb == A64_FP && d1 < -256) {
                    int32_t soff = (int32_t)sp_fsz + d1;
                    if (soff >= 0) { mb = A64_SP; mo = soff; }
                }
                if      (o1.op == IR_MOV_MR64) a.str64(A64_ZR, mb, mo);
                else if (o1.op == IR_MOV_MR32) a.str32(A64_ZR, mb, mo);
                else if (o1.op == IR_MOV_MR16) a.strh(A64_ZR, mb, mo);
                else                           a.strb(A64_ZR, mb, mo);
                return 2u;
            }
        }
        // Wave 41: MOV_RI 0 tmp; independent MOV_MR [b1+d1], v1; MOV_MR [b2+d2], tmp -> str v1; str xzr/wzr
        if (i + 2u < c_e && (o1.flags & 0x31u) == 0u &&
            (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 || o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
            (o1.r1 & 15u) != tmp && (o1.r2 & 15u) != tmp) {
            const IrOp& o2 = ops[i + 2u];
            if ((o2.flags & 0x31u) == 0u &&
                (o2.op == IR_MOV_MR64 || o2.op == IR_MOV_MR32 || o2.op == IR_MOV_MR16 || o2.op == IR_MOV_MR8) &&
                (o2.r2 & 15u) == tmp && (o2.r1 & 15u) != tmp &&
                a64_reg_dead_next(i + 3u, n, ops, tmp)) {
                uint8_t b1 = o1.r1 & 15u, v1 = o1.r2 & 15u;
                uint8_t b2 = o2.r1 & 15u;
                int32_t d1 = (int32_t)(int64_t)o1.imm, d2 = (int32_t)(int64_t)o2.imm;
                bool ext1 = (ext && b1 == RBP && d1 < 0 && ext->find(d1) >= 0);
                bool ext2 = (ext && b2 == RBP && d2 < 0 && ext->find(d2) >= 0);
                uint8_t xv1 = x64_to_a64_reg(v1);
                if (!ext1 && !ext2 && xv1 != A64_SP) {
                    uint8_t mb1 = x64_to_a64_reg(b1); int32_t mo1 = d1;
                    if (sp_fsz > 0u && mb1 == A64_FP && d1 < -256) {
                        int32_t soff = (int32_t)sp_fsz + d1;
                        if (soff >= 0) { mb1 = A64_SP; mo1 = soff; }
                    }
                    uint8_t mb2 = x64_to_a64_reg(b2); int32_t mo2 = d2;
                    if (sp_fsz > 0u && mb2 == A64_FP && d2 < -256) {
                        int32_t soff = (int32_t)sp_fsz + d2;
                        if (soff >= 0) { mb2 = A64_SP; mo2 = soff; }
                    }
                    if      (o1.op == IR_MOV_MR64) a.str64(xv1, mb1, mo1);
                    else if (o1.op == IR_MOV_MR32) a.str32(xv1, mb1, mo1);
                    else if (o1.op == IR_MOV_MR16) a.strh(xv1, mb1, mo1);
                    else                           a.strb(xv1, mb1, mo1);
                    if      (o2.op == IR_MOV_MR64) a.str64(A64_ZR, mb2, mo2);
                    else if (o2.op == IR_MOV_MR32) a.str32(A64_ZR, mb2, mo2);
                    else if (o2.op == IR_MOV_MR16) a.strh(A64_ZR, mb2, mo2);
                    else                           a.strb(A64_ZR, mb2, mo2);
                    return 3u;
                }
            }
        }
    }

    // Pattern D-shift-alu (Wave 39/40): SHL/SHR/SAR_I64 tmp, sh; [ext_load tmp2, xe;] ADD/SUB/AND/OR/XOR_RR [; MOV/MOVSXD/ext_store] -> 1-insn shifted-reg ALU
    if ((o0.op == IR_SHL_I64 || o0.op == IR_SHR_I64 || o0.op == IR_SAR_I64) && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u, sh = o0.r2;
        uint8_t sht = (o0.op == IR_SHL_I64) ? 0u : ((o0.op == IR_SHR_I64) ? 1u : 2u);
        // Wave 40: SHL/SHR/SAR_I64 tmp, sh; ext_load tmp2, xe; ALU_RR r1, r2 [; MOV/MOVSXD/ext_store]
        if (ext && i + 2u < c_e && (o1.flags & 0x31u) == 0u &&
            (o1.op == IR_MOV_RM64 || o1.op == IR_MOV_RM32 || o1.op == IR_MOVSXD_RM) &&
            (o1.r2 & 15u) == RBP && (int32_t)(int64_t)o1.imm < 0 && (o1.r1 & 15u) != tmp) {
            int ei = ext->find((int32_t)(int64_t)o1.imm);
            if (ei >= 0) {
                uint8_t k = ext->kind[ei];
                bool is64_v = (o1.op == IR_MOV_RM64 && (k == 1u || k == 2u || k == 11u));
                bool is32_v = (o1.op == IR_MOV_RM32 && (k == 2u || k == 3u || k == 4u || k == 11u || k == 12u)) ||
                              (o1.op == IR_MOVSXD_RM && (k == 2u || k == 3u || k == 4u || k == 11u || k == 12u));
                if (is64_v || is32_v) {
                    uint8_t tmp2 = o1.r1 & 15u, xe = ext->a64_reg[ei];
                    const IrOp& o2 = ops[i + 2u];
                    bool op64_e = (o2.op == IR_ADD_RR64 || o2.op == IR_SUB_RR64 || o2.op == IR_AND_RR64 ||
                                   o2.op == IR_OR_RR64  || o2.op == IR_XOR_RR64);
                    bool op32_e = (o2.op == IR_ADD_RR32 || o2.op == IR_SUB_RR32 || o2.op == IR_AND_RR32 ||
                                   o2.op == IR_OR_RR32  || o2.op == IR_XOR_RR32);
                    bool sh_ok_e = (op64_e && is64_v && sh >= 1u && sh <= 63u) ||
                                   (op32_e && o0.op == IR_SHL_I64 && sh >= 1u && sh <= 31u);
                    if ((o2.flags & 0x31u) == 0u && sh_ok_e) {
                        uint8_t r1 = o2.r1 & 15u, r2 = o2.r2 & 15u;
                        bool is_sub_e = (o2.op == IR_SUB_RR64 || o2.op == IR_SUB_RR32);
                        bool pair_ok = (r1 == tmp2 && r2 == tmp) || (!is_sub_e && r1 == tmp && r2 == tmp2);
                        uint8_t xm = x64_to_a64_reg(tmp);
                        if (pair_ok && xm != A64_SP) {
                            auto emit_sh_alu_e = [&](uint8_t xd) {
                                if      (o2.op == IR_ADD_RR64 || o2.op == IR_ADD_RR32) a.add_rr_sh(op64_e, xd, xe, xm, sht, sh);
                                else if (o2.op == IR_SUB_RR64 || o2.op == IR_SUB_RR32) a.sub_rr_sh(op64_e, xd, xe, xm, sht, sh);
                                else if (o2.op == IR_AND_RR64 || o2.op == IR_AND_RR32) a.and_rr_sh(op64_e, xd, xe, xm, sht, sh);
                                else if (o2.op == IR_OR_RR64  || o2.op == IR_OR_RR32)  a.orr_rr_sh(op64_e, xd, xe, xm, sht, sh);
                                else                                                    a.eor_rr_sh(op64_e, xd, xe, xm, sht, sh);
                            };
                            // Optional 4th op: ext_store [RBP, -ext2], r1 or MOV/MOVSXD dst, r1
                            if (i + 3u < c_e && !next_reads_flags(i + 4u)) {
                                const IrOp& o3 = ops[i + 3u];
                                if ((o3.flags & 0x31u) == 0u &&
                                    (o3.op == IR_MOV_MR64 || o3.op == IR_MOV_MR32) &&
                                    (o3.r1 & 15u) == RBP && (int32_t)(int64_t)o3.imm < 0 &&
                                    (o3.r2 & 15u) == r1) {
                                    int ei2 = ext->find((int32_t)(int64_t)o3.imm);
                                    if (ei2 >= 0) {
                                        uint8_t k2 = ext->kind[ei2];
                                        bool st_ok = (op64_e && o3.op == IR_MOV_MR64) ||
                                                     (!op64_e && o3.op == IR_MOV_MR32 && (k2 == 3u || k2 == 4u || k2 == 11u || k2 == 12u)) ||
                                                     (!op64_e && o3.op == IR_MOV_MR64 && (k2 == 1u || k2 == 2u || k2 == 11u));
                                        if (st_ok &&
                                            a64_reg_dead_next(i + 4u, n, ops, r1) &&
                                            a64_reg_dead_next(i + 4u, n, ops, r2)) {
                                            emit_sh_alu_e(ext->a64_reg[ei2]);
                                            return 4u;
                                        }
                                    }
                                }
                                bool o3_mov = (o3.op == IR_MOV_RR64 || (!op64_e && o3.op == IR_MOV_RR32));
                                bool o3_sxd = (!op64_e && o3.op == IR_MOVSXD_RR);
                                if ((o3_mov || o3_sxd) && (o3.flags & 0x31u) == 0u && (o3.r2 & 15u) == r1) {
                                    uint8_t dst = o3.r1 & 15u, xd = x64_to_a64_reg(dst);
                                    if (xd != A64_SP &&
                                        (dst == r1 || a64_reg_dead_next(i + 4u, n, ops, r1)) &&
                                        (dst == r2 || a64_reg_dead_next(i + 4u, n, ops, r2))) {
                                        emit_sh_alu_e(xd);
                                        if (o3_sxd && !a64_is_32bit_only_consumer(i + 4u, n, ops, dst)) {
                                            a.sxtw64(xd, xd);
                                        }
                                        return 4u;
                                    }
                                }
                            }
                            uint8_t xd = x64_to_a64_reg(r1);
                            if (xd != A64_SP && !next_reads_flags(i + 3u) &&
                                a64_reg_dead_next(i + 3u, n, ops, r2)) {
                                emit_sh_alu_e(xd);
                                return 3u;
                            }
                        }
                    }
                }
            }
        }
        bool op64 = (o1.op == IR_ADD_RR64 || o1.op == IR_SUB_RR64 || o1.op == IR_AND_RR64 ||
                     o1.op == IR_OR_RR64  || o1.op == IR_XOR_RR64);
        bool op32 = (o1.op == IR_ADD_RR32 || o1.op == IR_SUB_RR32 || o1.op == IR_AND_RR32 ||
                     o1.op == IR_OR_RR32  || o1.op == IR_XOR_RR32);
        bool sh_ok = (op64 && sh >= 1u && sh <= 63u) ||
                     (op32 && o0.op == IR_SHL_I64 && sh >= 1u && sh <= 31u);
        if ((o1.flags & 0x31u) == 0u && sh_ok) {
            uint8_t r1 = o1.r1 & 15u, r2 = o1.r2 & 15u;
            bool is_sub = (o1.op == IR_SUB_RR64 || o1.op == IR_SUB_RR32);
            if (r1 != r2 && (r2 == tmp || (!is_sub && r1 == tmp))) {
                uint8_t other = (r1 == tmp) ? r2 : r1;
                uint8_t xn = x64_to_a64_reg(other), xm = x64_to_a64_reg(tmp);
                if (xn != A64_SP && xm != A64_SP) {
                    auto emit_sh_alu = [&](uint8_t xd) {
                        if      (o1.op == IR_ADD_RR64 || o1.op == IR_ADD_RR32) a.add_rr_sh(op64, xd, xn, xm, sht, sh);
                        else if (o1.op == IR_SUB_RR64 || o1.op == IR_SUB_RR32) a.sub_rr_sh(op64, xd, xn, xm, sht, sh);
                        else if (o1.op == IR_AND_RR64 || o1.op == IR_AND_RR32) a.and_rr_sh(op64, xd, xn, xm, sht, sh);
                        else if (o1.op == IR_OR_RR64  || o1.op == IR_OR_RR32)  a.orr_rr_sh(op64, xd, xn, xm, sht, sh);
                        else                                                    a.eor_rr_sh(op64, xd, xn, xm, sht, sh);
                    };
                    if (i + 2u < c_e && !next_reads_flags(i + 3u)) {
                        const IrOp& o2 = ops[i + 2u];
                        bool o2_mov = (o2.op == IR_MOV_RR64 || (!op64 && o2.op == IR_MOV_RR32));
                        bool o2_sxd = (!op64 && o2.op == IR_MOVSXD_RR);
                        if ((o2_mov || o2_sxd) && (o2.flags & 0x31u) == 0u && (o2.r2 & 15u) == r1) {
                            uint8_t dst = o2.r1 & 15u, xd = x64_to_a64_reg(dst);
                            if (xd != A64_SP &&
                                (dst == r1 || a64_reg_dead_next(i + 3u, n, ops, r1)) &&
                                (dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                                emit_sh_alu(xd);
                                if (o2_sxd && !a64_is_32bit_only_consumer(i + 3u, n, ops, dst)) {
                                    a.sxtw64(xd, xd);
                                }
                                return 3u;
                            }
                        }
                    }
                    uint8_t xd = x64_to_a64_reg(r1);
                    if (xd != A64_SP && !next_reads_flags(i + 2u) &&
                        (r1 == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                        emit_sh_alu(xd);
                        return 2u;
                    }
                }
            }
        }
    }

    // Pattern C-lea-mem (Wave 37): IR_LEA tmp, [base + d0]; LOAD/STORE [tmp + d1] -> 1-insn ldr/str [base, d0 + d1]
    if (o0.op == IR_LEA && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u, base = o0.r2 & 15u;
        int64_t sum = (int64_t)(int32_t)o0.imm + (int64_t)(int32_t)o1.imm;
        if ((o1.flags & 0x31u) == 0u && base != RSP && base != RBP &&
            sum >= -0x7FFF0000LL && sum <= 0x7FFF0000LL) {
            uint8_t xb = x64_to_a64_reg(base);
            int32_t disp = (int32_t)sum;
            if (xb != A64_SP && (o1.r2 & 15u) == tmp &&
                (o1.op == IR_MOV_RM64 || o1.op == IR_MOV_RM32 || o1.op == IR_MOVSXD_RM ||
                 o1.op == IR_MOVZX_RM16 || o1.op == IR_MOVSX_RM16 ||
                 o1.op == IR_MOVZX_RM8 || o1.op == IR_MOVSX_RM8)) {
                uint8_t dst = o1.r1 & 15u, xd = x64_to_a64_reg(dst);
                if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                    if      (o1.op == IR_MOV_RM64)   a.ldr64(xd, xb, disp);
                    else if (o1.op == IR_MOV_RM32)   a.ldr32(xd, xb, disp);
                    else if (o1.op == IR_MOVSXD_RM)  a.ldrsw(xd, xb, disp);
                    else if (o1.op == IR_MOVZX_RM16) a.ldrh(xd, xb, disp);
                    else if (o1.op == IR_MOVSX_RM16) a.ldrsh64(xd, xb, disp);
                    else if (o1.op == IR_MOVZX_RM8)  a.ldrb(xd, xb, disp);
                    else                             a.ldrsb64(xd, xb, disp);
                    return 2u;
                }
            }
            if (xb != A64_SP && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) != tmp &&
                (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 || o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
                a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                uint8_t xv = x64_to_a64_reg(o1.r2);
                if (xv != A64_SP) {
                    if      (o1.op == IR_MOV_MR64) a.str64(xv, xb, disp);
                    else if (o1.op == IR_MOV_MR32) a.str32(xv, xb, disp);
                    else if (o1.op == IR_MOV_MR16) a.strh(xv, xb, disp);
                    else                           a.strb(xv, xb, disp);
                    return 2u;
                }
            }
        }
    }

    // Pattern D-shiftmask (Wave 37): AND_RI RCX, 63/31; SHL/SHR/SAR_CL dst, RCX -> 1-insn ARM64 shift (auto-masks count)
    if ((o0.op == IR_AND_RI64 || o0.op == IR_AND_RI32) && (o0.r1 & 15u) == RCX && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint64_t mask = (o0.op == IR_AND_RI32) ? (uint64_t)(uint32_t)o0.imm : (uint64_t)(int64_t)(int32_t)o0.imm;
        bool sh64 = (o1.op == IR_SHL_CL64 || o1.op == IR_SHR_CL64 || o1.op == IR_SAR_CL64);
        bool sh32 = (o1.op == IR_SHL_CL32 || o1.op == IR_SHR_CL32 || o1.op == IR_SAR_CL32);
        if ((o1.flags & 0x31u) == 0u && ((sh64 && mask == 63ULL) || (sh32 && mask == 31ULL)) &&
            (o1.r1 & 15u) != RCX && !next_reads_flags(i + 2u) &&
            a64_reg_dead_next(i + 2u, n, ops, RCX)) {
            uint8_t xd = x64_to_a64_reg(o1.r1), xc = x64_to_a64_reg(RCX);
            if (xd != A64_SP && xc != A64_SP) {
                a64_emit_alu3(o1, xd, xd, xc, a);
                return 2u;
            }
        }
    }

    // Pattern B-ext (Wave 12A): MOVSXD/SX/ZX tmp, src; MOV_RR64 dst, tmp -> 1-insn extend directly into dst!
    // Wave 23: Also fuse MOVZX/SX_RR8/16 tmp, src; CMP_RR32 other, tmp -> 1-insn CMP Wother, Wsrc, UXTB/UXTH/SXTB/SXTH!
    if (i + 1u < c_e &&
        (o0.op == IR_MOVSXD_RR || o0.op == IR_MOVSX_RR8 || o0.op == IR_MOVZX_RR8 ||
         o0.op == IR_MOVSX_RR16 || o0.op == IR_MOVZX_RR16)) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u, src = o0.r2 & 15u;
        if ((o1.flags & 0x31u) == 0u && o1.op == IR_CMP_RR32 && o0.op != IR_MOVSXD_RR &&
            (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp &&
            a64_reg_dead_next(i + 2u, n, ops, tmp)) {
            uint8_t xr1 = x64_to_a64_reg(o1.r1), xs = x64_to_a64_reg(src);
            if (xr1 != A64_SP && xs != A64_SP) {
                uint8_t opt = (o0.op == IR_MOVZX_RR8) ? 0u : (o0.op == IR_MOVZX_RR16 ? 1u : (o0.op == IR_MOVSX_RR8 ? 4u : 5u));
                a.subs_ext32(A64_ZR, xr1, xs, opt);
                return 2u;
            }
        }
        if ((o1.flags & 0x31u) == 0u && o1.op == IR_MOV_RR64 && (o1.r2 & 15u) == tmp) {
            uint8_t dst = o1.r1 & 15u;
            uint8_t xd = x64_to_a64_reg(dst), xs = x64_to_a64_reg(src);
            if (dst != tmp && xd != A64_SP && xs != A64_SP && a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                if      (o0.op == IR_MOVSXD_RR)   a.sxtw64(xd, xs);
                else if (o0.op == IR_MOVSX_RR8)   a.sxtb64(xd, xs);
                else if (o0.op == IR_MOVZX_RR8)   a.uxtb32(xd, xs);
                else if (o0.op == IR_MOVSX_RR16)  a.sxth64(xd, xs);
                else                              a.uxth32(xd, xs);
                return 2u;
            }
        }
    }

    // Pattern A-addchain (Wave 32): LEA/ADD_RI64/SUB_RI64 dst, [src + d1]; ADD_RI64/SUB_RI64/LEA dst, d2 -> 1-insn add_any_imm
    if (i + 1u < c_e &&
        (o0.op == IR_LEA || o0.op == IR_ADD_RI64 || o0.op == IR_SUB_RI64)) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t dst = o0.r1 & 15u;
        uint8_t src = (o0.op == IR_LEA) ? (o0.r2 & 15u) : dst;
        if (dst != RSP && src != RSP && (o1.flags & 0x31u) == 0u &&
            (o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64 ||
             (o1.op == IR_LEA && (o1.r2 & 15u) == dst)) &&
            (o1.r1 & 15u) == dst && !next_reads_flags(i + 2u)) {
            int64_t d1 = (int64_t)(int32_t)(int64_t)o0.imm;
            if (o0.op == IR_SUB_RI64) d1 = -d1;
            int64_t d2 = (int64_t)(int32_t)(int64_t)o1.imm;
            if (o1.op == IR_SUB_RI64) d2 = -d2;
            int64_t tot = d1 + d2;
            uint8_t xd = x64_to_a64_reg(dst), xs = x64_to_a64_reg(src);
            if (xd != A64_SP && xs != A64_SP && tot >= -2147483647LL && tot <= 2147483647LL) {
                a.add_any_imm(true, xd, xs, (int32_t)tot);
                return 2u;
            }
        }
    }

    // Pattern C-movri-selfmov32 (Wave 43): MOV_RI32 tmp, imm; MOV_RR32 tmp, tmp -> 1-insn mov_imm32 (already zero-extends)
    if (o0.op == IR_MOV_RI32 && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u;
        if (o1.op == IR_MOV_RR32 && (o1.flags & 0x31u) == 0u &&
            (o1.r1 & 15u) == tmp && (o1.r2 & 15u) == tmp) {
            uint8_t xd = x64_to_a64_reg(tmp);
            if (xd != A64_SP) {
                a.mov_imm32(xd, (uint32_t)o0.imm);
                return 2u;
            }
        }
    }

    // Pattern C-load-mov (Wave 43): LOAD tmp, [base+disp]; MOV_RR64/32 dst, tmp -> 1-insn LOAD dst, [base+disp]
    if ((o0.op == IR_MOV_RM64 || o0.op == IR_MOV_RM32 || o0.op == IR_MOVSXD_RM ||
         o0.op == IR_MOVZX_RM16 || o0.op == IR_MOVSX_RM16 ||
         o0.op == IR_MOVZX_RM8 || o0.op == IR_MOVSX_RM8) && i + 1u < c_e) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u, base = o0.r2 & 15u;
        int32_t d0 = (int32_t)(int64_t)o0.imm;
        bool is_rbp = (base == RBP);
        bool is_ext_src = (ext && is_rbp && d0 < 0 && ext->find(d0) >= 0);
        bool is_rbp_arg = (is_rbp && d0 >= 16);
        bool mov_ok = (o1.op == IR_MOV_RR64) ||
                      (o1.op == IR_MOV_RR32 && (o0.op == IR_MOV_RM32 || o0.op == IR_MOVZX_RM16 || o0.op == IR_MOVZX_RM8));
        if (!is_ext_src && base != RSP && (!is_rbp_arg || o0.op == IR_MOV_RM64) &&
            mov_ok && (o1.flags & 0x31u) == 0u && (o1.r2 & 15u) == tmp) {
            uint8_t dst = o1.r1 & 15u;
            uint8_t xd = x64_to_a64_reg(dst), xb = x64_to_a64_reg(base);
            if (xd != A64_SP && xb != A64_SP &&
                (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                if (is_rbp_arg) {
                    if      (d0 == 16) a.mov_rr(true, xd, 6);
                    else if (d0 == 24) a.mov_rr(true, xd, 7);
                    else               a.ldr64(xd, A64_FP, d0 - 16);
                    return 2u;
                }
                uint8_t mb = xb; int32_t mo = d0;
                if (sp_fsz > 0u && xb == A64_FP && d0 < -256) {
                    int32_t soff = (int32_t)sp_fsz + d0;
                    if (soff >= 0) { mb = A64_SP; mo = soff; }
                }
                if      (o0.op == IR_MOV_RM64)   a.ldr64(xd, mb, mo);
                else if (o0.op == IR_MOV_RM32)   a.ldr32(xd, mb, mo);
                else if (o0.op == IR_MOVSXD_RM)  a.ldrsw(xd, mb, mo);
                else if (o0.op == IR_MOVZX_RM16) a.ldrh(xd, mb, mo);
                else if (o0.op == IR_MOVSX_RM16) a.ldrsh64(xd, mb, mo);
                else if (o0.op == IR_MOVZX_RM8)  a.ldrb(xd, mb, mo);
                else                             a.ldrsb64(xd, mb, mo);
                return 2u;
            }
        }
    }

    // Pattern B: ALU tmp, [src2]; MOV_RR64/32 dst, tmp (when tmp is dead after MOV, or redundant 32-bit self-mov)
    bool is64 = false, uses_r2 = false, uses_cl = false;
    if (i + 1u < c_e && a64_is_alu3_op(o0.op, is64, uses_r2, uses_cl)) {
        const IrOp& o1 = ops[i + 1u];
        uint8_t tmp = o0.r1 & 15u;
        bool shl32_ok = (o0.op == IR_SHL_I64 && o0.r2 >= 1u && o0.r2 <= 31u && o1.op == IR_MOV_RR32);
        bool mov_ok = (o1.op == IR_MOV_RR64) || (!is64 && o1.op == IR_MOV_RR32) || shl32_ok;
        if (mov_ok && (o1.flags & 0x31u) == 0u && (o1.r2 & 15u) == tmp &&
            !next_reads_flags(i + 2u)) {
            uint8_t dst = o1.r1 & 15u;
            uint8_t xd = x64_to_a64_reg(dst);
            uint8_t xn = x64_to_a64_reg(tmp);
            uint8_t xm = uses_r2 ? x64_to_a64_reg(o0.r2 & 15u) : (uses_cl ? x64_to_a64_reg(RCX) : 0u);
            if (xd != A64_SP && xn != A64_SP &&
                ((!uses_r2 && !uses_cl) || xm != A64_SP) &&
                (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                if (shl32_ok) a.lsl_imm32(xd, xn, o0.r2);
                else          a64_emit_alu3(o0, xd, xn, xm, a);
                return 2u;
            }
        }
    }
    return 0u;
}


__device__ __noinline__ uint32_t try_emit_ccmp_arm64(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* __restrict__ ops, Arm64Asm& a)
{
    // Wave 46/47: Fuse 2+ short-circuit OR/AND branch chains with shared target T:
    //   JCC cc1, T; (CMP/TEST op_k; JCC cc_{k+1}, T)+
    // -> (CCMP/CCMN op_k, #nzcv_true(cc_{k+1}), (cc_k ^ 1))+; B.cc_last T
    auto nzcv_true = [](uint8_t c) -> uint8_t {
        switch (c) {
            case 0:  return 0x4u; // EQ: Z=1
            case 1:  return 0x0u; // NE: Z=0
            case 2:  return 0x2u; // CS/HS: C=1
            case 3:  return 0x0u; // CC/LO: C=0
            case 4:  return 0x8u; // MI: N=1
            case 5:  return 0x0u; // PL: N=0
            case 8:  return 0x2u; // HI: C=1, Z=0
            case 9:  return 0x4u; // LS: Z=1
            case 10: return 0x0u; // GE: N==V
            case 11: return 0x8u; // LT: N!=V
            case 12: return 0x0u; // GT: Z=0, N==V
            case 13: return 0x4u; // LE: Z=1
            default: return 0xFFu;
        }
    };
    auto can_ccmp = [](const IrOp& o1, uint8_t c2) -> bool {
        uint8_t op1 = o1.op;
        if (op1 == IR_CMP_RR64 || op1 == IR_CMP_RR32) {
            return x64_to_a64_reg(o1.r1) != A64_SP && x64_to_a64_reg(o1.r2) != A64_SP;
        }
        if (op1 == IR_CMP_RI64 || op1 == IR_CMP_RI32) {
            if (x64_to_a64_reg(o1.r1) == A64_SP) return false;
            int32_t simm = (int32_t)(int64_t)o1.imm;
            return simm >= -31 && simm <= 31;
        }
        if ((op1 == IR_TEST_RR64 || op1 == IR_TEST_RR32) && (o1.r1 & 15u) == (o1.r2 & 15u)) {
            if (c2 == 2u || c2 == 3u || c2 == 8u || c2 == 9u) return false;
            return x64_to_a64_reg(o1.r1) != A64_SP;
        }
        return false;
    };
    if (i + 2u >= c_e) return 0u;
    const IrOp& o0 = ops[i];
    if (o0.op != IR_JCC || (o0.flags & 0x30u) != 0u) return 0u;
    uint32_t tgt = (uint32_t)o0.imm;
    if (tgt >= n) return 0u;
    uint8_t c_prev = x64_cc_to_a64(o0.r1);
    if (nzcv_true(c_prev) == 0xFFu) return 0u;

    uint32_t links = 0u;
    uint8_t c_last = c_prev;
    while (links < 8u && i + 2u + links * 2u < c_e) {
        const IrOp& oc = ops[i + 1u + links * 2u];
        const IrOp& oj = ops[i + 2u + links * 2u];
        if (oj.op != IR_JCC || (oc.flags & 0x31u) != 0u || (oj.flags & 0x31u) != 0u) break;
        if ((uint32_t)oj.imm != tgt) break;
        uint8_t c_next = x64_cc_to_a64(oj.r1);
        if (nzcv_true(c_next) == 0xFFu || !can_ccmp(oc, c_next)) break;
        links++;
        c_last = c_next;
    }
    if (links == 0u) return 0u;

    uint32_t consumed = 1u + links * 2u;
    uint32_t after = i + consumed;
    while (after < n && ops[after].op == IR_NOP) after++;
    if (after < n && (ops[after].op == IR_JCC || ops[after].op == IR_SETCC)) return 0u;
    uint32_t t_after = tgt;
    while (t_after < n && ops[t_after].op == IR_NOP) t_after++;
    if (t_after < n && (ops[t_after].op == IR_JCC || ops[t_after].op == IR_SETCC)) return 0u;

    c_prev = x64_cc_to_a64(o0.r1);
    for (uint32_t k = 0u; k < links; k++) {
        const IrOp& oc = ops[i + 1u + k * 2u];
        const IrOp& oj = ops[i + 2u + k * 2u];
        uint8_t c_next = x64_cc_to_a64(oj.r1);
        uint8_t nzcv = nzcv_true(c_next);
        uint8_t inv_c = c_prev ^ 1u;
        uint8_t op1 = oc.op;
        if (op1 == IR_CMP_RR64 || op1 == IR_CMP_RR32) {
            a.ccmp_rr(op1 == IR_CMP_RR64, x64_to_a64_reg(oc.r1), x64_to_a64_reg(oc.r2), nzcv, inv_c);
        } else if (op1 == IR_CMP_RI64 || op1 == IR_CMP_RI32) {
            int32_t simm = (int32_t)(int64_t)oc.imm;
            if (simm >= 0) a.ccmp_imm(op1 == IR_CMP_RI64, x64_to_a64_reg(oc.r1), (uint8_t)simm, nzcv, inv_c);
            else           a.ccmn_imm(op1 == IR_CMP_RI64, x64_to_a64_reg(oc.r1), (uint8_t)(-simm), nzcv, inv_c);
        } else {
            a.ccmp_imm(op1 == IR_TEST_RR64, x64_to_a64_reg(oc.r1), 0u, nzcv, inv_c);
        }
        c_prev = c_next;
    }
    a.b_cond(c_last, 0);
    return consumed;
}

__device__ __forceinline__ bool try_emit_cbz_arm64(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* __restrict__ ops, Arm64Asm& a)
{
    if (i + 1u >= c_e) return false;
    const IrOp& o0 = ops[i];
    const IrOp& o1 = ops[i + 1u];
    if (o1.op != IR_JCC || (o1.flags & 1u) != 0u) return false;
    bool is_eq_ne = (o1.r1 == 0x4u || o1.r1 == 0x5u);
    bool is_lt_ge = (o1.r1 == CC_L || o1.r1 == CC_GE); // Wave 45: sign-bit TBZ/TBNZ #31/#63
    if (!is_eq_ne && !is_lt_ge) return false;
    uint32_t tgt = (uint32_t)o1.imm;
    uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
    if (is_eq_ne ? (dist > 32000u) : (dist > 1200u)) return false;
    // Ensure flags are not read by the immediately following instruction
    uint32_t after = i + 2u;
    while (after < n && ops[after].op == IR_NOP) after++;
    if (after < n && (ops[after].op == IR_JCC || ops[after].op == IR_SETCC)) return false;

    bool is64 = false;
    uint8_t rt = 0xFFu;
    if ((o0.op == IR_TEST_RR64 || o0.op == IR_TEST_RR32) && (o0.r1 & 15u) == (o0.r2 & 15u)) {
        is64 = (o0.op == IR_TEST_RR64);
        rt = x64_to_a64_reg(o0.r1);
    } else if ((o0.op == IR_CMP_RI64 || o0.op == IR_CMP_RI32) && o0.imm == 0ULL) {
        is64 = (o0.op == IR_CMP_RI64);
        rt = x64_to_a64_reg(o0.r1);
    } else {
        return false;
    }
    if (rt == A64_SP) return false;
    if (o1.r1 == 0x4u)      a.cbz(is64, rt, 0);
    else if (o1.r1 == 0x5u) a.cbnz(is64, rt, 0);
    else if (o1.r1 == CC_L) a.tbnz(rt, is64 ? 63u : 31u, 0);
    else                    a.tbz(rt, is64 ? 63u : 31u, 0);
    return true;
}

__device__ __forceinline__ uint32_t try_emit_tbz_arm64(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* __restrict__ ops, Arm64Asm& a,
    uint32_t sp_fsz = 0u, const A64ExtRegs* ext = nullptr)
{
    if (i + 2u >= c_e) return 0u;
    const IrOp& o0 = ops[i];
    const IrOp& o1 = ops[i + 1u];
    const IrOp& o2 = ops[i + 2u];
    if ((o0.flags & 0x30u) != 0u || (o1.flags & 0x31u) != 0u || (o2.flags & 0x31u) != 0u) return 0u;
    if (o2.op != IR_JCC) return 0u;
    uint32_t tgt = (uint32_t)o2.imm;
    uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
    if (dist > 1200u) return 0u; // strictly inside ±32 KiB imm14
    uint32_t after = i + 3u;
    while (after < n && ops[after].op == IR_NOP) after++;
    if (after < n && (ops[after].op == IR_JCC || ops[after].op == IR_SETCC)) return 0u;

    // Wave 48B: MOVZX_RM8/16 dst, [base+off]; CMP_RI32/64 dst, 0x80/0x7F/0x8000/0x7FFF; JCC
    // -> 2-insn LDRB/LDRH w_dst, [base, #off]; TBZ/TBNZ w_dst, #7/#15, tgt (works even when dst is live!)
    if (o0.op == IR_MOVZX_RM8 || o0.op == IR_MOVZX_RM16) {
        uint8_t dst = o0.r1 & 15u, base = o0.r2 & 15u;
        int32_t disp = (int32_t)(int64_t)o0.imm;
        bool is_ext_slot = (base == RBP && ext && disp < 0 && ext->find(disp) >= 0);
        if (!is_ext_slot && (o1.op == IR_CMP_RI32 || o1.op == IR_CMP_RI64) && (o1.r1 & 15u) == dst) {
            uint8_t bit = (o0.op == IR_MOVZX_RM8) ? 7u : 15u;
            uint64_t hi = 1ULL << bit;
            uint64_t lo = hi - 1ULL;
            uint8_t cc = o2.r1;
            bool is_tbz  = (o1.imm == hi && (cc == CC_L  || cc == CC_B))  || (o1.imm == lo && (cc == CC_LE || cc == CC_BE));
            bool is_tbnz = (o1.imm == hi && (cc == CC_GE || cc == CC_AE)) || (o1.imm == lo && (cc == CC_G  || cc == CC_A));
            if (is_tbz || is_tbnz) {
                uint8_t xd = x64_to_a64_reg(dst);
                uint8_t xb = x64_to_a64_reg(base);
                int32_t off = disp;
                if (sp_fsz > 0u && xb == A64_FP && off < -256) {
                    int32_t soff = (int32_t)sp_fsz + off;
                    if (soff >= 0) { xb = A64_SP; off = soff; }
                }
                int sh = (o0.op == IR_MOVZX_RM16) ? 1 : 0;
                uint32_t sc = 1u << sh;
                bool fits = (off >= -256 && off <= 255) ||
                            (off >= 0 && ((uint32_t)off & (sc - 1u)) == 0u && ((uint32_t)off >> sh) < 4096u);
                if (xd != A64_SP && fits) {
                    if (o0.op == IR_MOVZX_RM8) a.ldrb(xd, xb, off);
                    else                       a.ldrh(xd, xb, off);
                    if (is_tbz) a.tbz(xd, bit, 0);
                    else        a.tbnz(xd, bit, 0);
                    return 3u;
                }
            }
        }
        return 0u;
    }

    // Wave 38: MOVZX_RR8/16 tmp, src; CMP_RI32/64 tmp, 0x80/0x7F/0x8000/0x7FFF; JCC -> 1-insn TBZ/TBNZ w_src, #7/#15
    if (o0.op == IR_MOVZX_RR8 || o0.op == IR_MOVZX_RR16) {
        uint8_t tmp = o0.r1 & 15u;
        if ((o1.op == IR_CMP_RI32 || o1.op == IR_CMP_RI64) && (o1.r1 & 15u) == tmp) {
            uint8_t bit = (o0.op == IR_MOVZX_RR8) ? 7u : 15u;
            uint64_t hi = 1ULL << bit;
            uint64_t lo = hi - 1ULL;
            uint8_t cc = o2.r1;
            bool is_tbz  = (o1.imm == hi && (cc == CC_L  || cc == CC_B))  || (o1.imm == lo && (cc == CC_LE || cc == CC_BE));
            bool is_tbnz = (o1.imm == hi && (cc == CC_GE || cc == CC_AE)) || (o1.imm == lo && (cc == CC_G  || cc == CC_A));
            if ((is_tbz || is_tbnz) &&
                a64_reg_dead_next(i + 3u, n, ops, tmp) &&
                tgt < n && a64_reg_dead_next(tgt, n, ops, tmp)) {
                uint8_t rt = x64_to_a64_reg(o0.r2);
                if (rt != A64_SP) {
                    if (is_tbz) a.tbz(rt, bit, 0);
                    else        a.tbnz(rt, bit, 0);
                    return 3u;
                }
            }
        }
        return 0u;
    }

    // Fuse: AND_RI64/32 tmp, (1<<bit); TEST/CMP tmp, 0; JCC E/NE -> 1-insn TBZ/TBNZ
    // Safe iff tmp is dead on BOTH fallthrough and branch target!
    if (o0.op != IR_AND_RI64 && o0.op != IR_AND_RI32) return 0u;
    if (o2.r1 != 0x4u && o2.r1 != 0x5u) return 0u;
    uint8_t tmp = o0.r1 & 15u;
    bool ok1 = ((o1.op == IR_TEST_RR64 || o1.op == IR_TEST_RR32) && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) == tmp) ||
               ((o1.op == IR_CMP_RI64 || o1.op == IR_CMP_RI32) && (o1.r1 & 15u) == tmp && o1.imm == 0ULL);
    if (!ok1) return 0u;
    uint64_t mask = (o0.op == IR_AND_RI32) ? (uint64_t)(uint32_t)o0.imm : (uint64_t)(int64_t)(int32_t)o0.imm;
    if (mask == 0ULL || (mask & (mask - 1ULL)) != 0ULL) return 0u;
    uint8_t bit = (uint8_t)__ffsll((long long)mask) - 1u;
    if (o0.op == IR_AND_RI32 && bit >= 32u) return 0u;
    if (!a64_reg_dead_next(i + 3u, n, ops, tmp)) return 0u;
    if (tgt >= n || !a64_reg_dead_next(tgt, n, ops, tmp)) return 0u;
    uint8_t rt = x64_to_a64_reg(tmp);
    if (rt == A64_SP) return 0u;
    if (o2.r1 == 0x4u) a.tbz(rt, bit, 0);
    else               a.tbnz(rt, bit, 0);
    return 3u;
}

__device__ __forceinline__ uint32_t try_emit_sxtw_cbz_arm64(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* __restrict__ ops, Arm64Asm& a)
{
    // Wave 23: Fuse MOVSXD_RR tmp, src; TEST/CMP tmp, 0; JCC E/NE -> 1-insn CBZ/CBNZ Wsrc
    if (i + 2u >= c_e) return 0u;
    const IrOp& o0 = ops[i];
    const IrOp& o1 = ops[i + 1u];
    const IrOp& o2 = ops[i + 2u];
    if (o0.op != IR_MOVSXD_RR || (o0.flags & 0x30u) != 0u) return 0u;
    if ((o1.flags & 0x31u) != 0u || (o2.flags & 0x31u) != 0u) return 0u;
    if (o2.op != IR_JCC || (o2.r1 != 0x4u && o2.r1 != 0x5u)) return 0u;
    uint32_t tgt = (uint32_t)o2.imm;
    uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
    if (dist > 32000u) return 0u;
    uint8_t tmp = o0.r1 & 15u;
    bool ok1 = ((o1.op == IR_TEST_RR64 || o1.op == IR_TEST_RR32) && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) == tmp) ||
               ((o1.op == IR_CMP_RI64 || o1.op == IR_CMP_RI32) && (o1.r1 & 15u) == tmp && o1.imm == 0ULL);
    if (!ok1) return 0u;
    uint32_t after = i + 3u;
    while (after < n && ops[after].op == IR_NOP) after++;
    if (after < n && (ops[after].op == IR_JCC || ops[after].op == IR_SETCC)) return 0u;
    if (!a64_reg_dead_next(i + 3u, n, ops, tmp)) return 0u;
    if (tgt >= n || !a64_reg_dead_next(tgt, n, ops, tmp)) return 0u;
    uint8_t xsrc = x64_to_a64_reg(o0.r2);
    if (xsrc == A64_SP) return 0u;
    if (o2.r1 == 0x4u) a.cbz(false, xsrc, 0);
    else               a.cbnz(false, xsrc, 0);
    return 3u;
}

__device__ __noinline__ uint32_t try_emit_call_fuse_arm64(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* __restrict__ ops, Arm64Asm& a,
    uint32_t sp_fsz, const A64ExtRegs* ext)
{
    if (i + 1u >= c_e) return 0u;
    const IrOp& o0 = ops[i];
    if ((o0.op != IR_CALL_SYM && o0.op != IR_CALL_R64) || (o0.flags & 0x30u) != 0u) return 0u;
    const IrOp& o1 = ops[i + 1u];
    if ((o1.flags & 0x31u) != 0u) return 0u;
    if (o1.op == IR_NOP || (o1.op == IR_ADD_RI64 && (o1.r1 & 15u) == RSP)) return 0u;

    auto emit_call = [&]() {
        if (o0.op == IR_CALL_SYM) a.bl_sym((uint32_t)o0.imm);
        else                      a.blr(x64_to_a64_reg(o0.r1));
    };
    auto fix_fp_base = [&](uint8_t base, int32_t off, uint8_t& out_base, int32_t& out_off) {
        if (sp_fsz > 0u && base == A64_FP && off < -256) {
            int32_t soff = (int32_t)sp_fsz + off;
            if (soff >= 0) { out_base = A64_SP; out_off = soff; return; }
        }
        out_base = base;
        out_off  = off;
    };
    auto next_reads_flags = [&](uint32_t after_idx) -> bool {
        while (after_idx < n && ops[after_idx].op == IR_NOP) after_idx++;
        if (after_idx >= n) return false;
        uint8_t nop = ops[after_idx].op;
        return (nop == IR_JCC || nop == IR_SETCC);
    };

    // Call-1 / Call-2 / Call-3: CALL; MOVSXD_RR [; MOV_RR64 / ext_store]
    if (o1.op == IR_MOVSXD_RR && (o1.r2 & 15u) == RAX) {
        uint8_t dst1 = o1.r1 & 15u;
        if (dst1 == RAX && i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
            const IrOp& o2 = ops[i + 2u];
            // Call-1b (Wave 21): CALL; MOVSXD_RR RAX, RAX; MOV_RR64 dst, RAX; TEST/CMP RAX, 0; JCC E/NE
            // -> bl; sxtw xdst, w0; cbz/cbnz xdst/wdst, tgt (eliminates mov x9, x0 + mov xdst, x9!)
            if (o2.op == IR_MOV_RR64 && (o2.r2 & 15u) == RAX && (o2.r1 & 15u) != RAX &&
                i + 4u < c_e && (ops[i + 3u].flags & 0x31u) == 0u && (ops[i + 4u].flags & 0x31u) == 0u &&
                ops[i + 4u].op == IR_JCC && (ops[i + 4u].r1 == 0x4u || ops[i + 4u].r1 == 0x5u)) {
                const IrOp& o3 = ops[i + 3u];
                uint32_t tgt = (uint32_t)ops[i + 4u].imm;
                uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
                bool c64 = (o3.op == IR_TEST_RR64 && (o3.r1 & 15u) == RAX && (o3.r2 & 15u) == RAX) ||
                           (o3.op == IR_CMP_RI64 && (o3.r1 & 15u) == RAX && o3.imm == 0ULL);
                bool c32 = (o3.op == IR_TEST_RR32 && (o3.r1 & 15u) == RAX && (o3.r2 & 15u) == RAX) ||
                           (o3.op == IR_CMP_RI32 && (o3.r1 & 15u) == RAX && o3.imm == 0ULL);
                uint8_t xd = x64_to_a64_reg(o2.r1);
                if ((c64 || c32) && xd != A64_SP && dist <= 32000u && !next_reads_flags(i + 5u) &&
                    a64_reg_dead_next(i + 5u, n, ops, RAX) &&
                    tgt < n && a64_reg_dead_next(tgt, n, ops, RAX)) {
                    emit_call();
                    a.sxtw64(xd, A64_X0);
                    if (ops[i + 4u].r1 == 0x4u) a.cbz(c64, xd, 0);
                    else                        a.cbnz(c64, xd, 0);
                    return 5u;
                }
            }
            // Call-1: CALL; MOVSXD_RR RAX, RAX; MOV_RR64 dst, RAX -> bl; sxtw xdst, w0
            if (o2.op == IR_MOV_RR64 && (o2.r2 & 15u) == RAX &&
                ((o2.r1 & 15u) == RAX || a64_reg_dead_next(i + 3u, n, ops, RAX))) {
                uint8_t xd = x64_to_a64_reg(o2.r1);
                if (xd != A64_SP) { emit_call(); a.sxtw64(xd, A64_X0); return 3u; }
            }
            // Call-2b (Wave 21): CALL; MOVSXD_RR RAX, RAX; ext_store [RBP, ext], RAX; TEST/CMP RAX, 0; JCC E/NE
            if (ext && ext->n > 0 && o2.op == IR_MOV_MR64 &&
                (o2.r1 & 15u) == RBP && (o2.r2 & 15u) == RAX && (int32_t)(int64_t)o2.imm < 0 &&
                i + 4u < c_e && (ops[i + 3u].flags & 0x31u) == 0u && (ops[i + 4u].flags & 0x31u) == 0u &&
                ops[i + 4u].op == IR_JCC && (ops[i + 4u].r1 == 0x4u || ops[i + 4u].r1 == 0x5u)) {
                int ei = ext->find((int32_t)(int64_t)o2.imm);
                if (ei >= 0) {
                    const IrOp& o3 = ops[i + 3u];
                    uint32_t tgt = (uint32_t)ops[i + 4u].imm;
                    uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
                    bool c64 = (o3.op == IR_TEST_RR64 && (o3.r1 & 15u) == RAX && (o3.r2 & 15u) == RAX) ||
                               (o3.op == IR_CMP_RI64 && (o3.r1 & 15u) == RAX && o3.imm == 0ULL);
                    bool c32 = (o3.op == IR_TEST_RR32 && (o3.r1 & 15u) == RAX && (o3.r2 & 15u) == RAX) ||
                               (o3.op == IR_CMP_RI32 && (o3.r1 & 15u) == RAX && o3.imm == 0ULL);
                    if ((c64 || c32) && dist <= 32000u && !next_reads_flags(i + 5u) &&
                        a64_reg_dead_next(i + 5u, n, ops, RAX) &&
                        tgt < n && a64_reg_dead_next(tgt, n, ops, RAX)) {
                        uint8_t xe = ext->a64_reg[ei];
                        emit_call();
                        a.sxtw64(xe, A64_X0);
                        if (ops[i + 4u].r1 == 0x4u) a.cbz(c64, xe, 0);
                        else                        a.cbnz(c64, xe, 0);
                        return 5u;
                    }
                }
            }
            // Call-2: CALL; MOVSXD_RR RAX, RAX; ext_store [RBP, ext], RAX -> bl; sxtw x_ext, w0
            if (ext && ext->n > 0 && o2.op == IR_MOV_MR64 &&
                (o2.r1 & 15u) == RBP && (o2.r2 & 15u) == RAX &&
                (int32_t)(int64_t)o2.imm < 0 && a64_reg_dead_next(i + 3u, n, ops, RAX)) {
                int ei = ext->find((int32_t)(int64_t)o2.imm);
                if (ei >= 0) { emit_call(); a.sxtw64(ext->a64_reg[ei], A64_X0); return 3u; }
            }
        }
        // Call-1c (Wave 42): CALL; MOVSXD_RR RAX, RAX; TEST/CMP RAX, 0; JCC E/NE -> bl; cbz/cbnz w0, tgt
        if (dst1 == RAX && i + 3u < c_e &&
            (ops[i + 2u].flags & 0x31u) == 0u && (ops[i + 3u].flags & 0x31u) == 0u &&
            ops[i + 3u].op == IR_JCC && (ops[i + 3u].r1 == 0x4u || ops[i + 3u].r1 == 0x5u)) {
            const IrOp& o2 = ops[i + 2u];
            uint32_t tgt = (uint32_t)ops[i + 3u].imm;
            uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
            bool c0 = (o2.op == IR_TEST_RR32 && (o2.r1 & 15u) == RAX && (o2.r2 & 15u) == RAX) ||
                      (o2.op == IR_CMP_RI32 && (o2.r1 & 15u) == RAX && o2.imm == 0ULL) ||
                      (o2.op == IR_TEST_RR64 && (o2.r1 & 15u) == RAX && (o2.r2 & 15u) == RAX) ||
                      (o2.op == IR_CMP_RI64 && (o2.r1 & 15u) == RAX && o2.imm == 0ULL);
            if (c0 && dist <= 32000u && !next_reads_flags(i + 4u) &&
                a64_reg_dead_next(i + 4u, n, ops, RAX) &&
                tgt < n && a64_reg_dead_next(tgt, n, ops, RAX)) {
                emit_call();
                if (ops[i + 3u].r1 == 0x4u) a.cbz(false, A64_X0, 0);
                else                        a.cbnz(false, A64_X0, 0);
                return 4u;
            }
        }
        // Call-1d (Wave 42): CALL; MOVSXD_RR RAX, RAX; CMP_RI32 RAX, imm -> bl; cmp w0, #imm
        if (dst1 == RAX && i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
            const IrOp& o2 = ops[i + 2u];
            if (o2.op == IR_CMP_RI32 && (o2.r1 & 15u) == RAX &&
                a64_reg_dead_next(i + 3u, n, ops, RAX)) {
                int64_t sd = (int64_t)(int32_t)o2.imm;
                if (sd >= 0 && sd < 4096) {
                    emit_call(); a.subs_imm(false, A64_ZR, A64_X0, (uint32_t)sd); return 3u;
                }
                if (sd < 0 && sd > -4096) {
                    emit_call(); a.adds_imm(false, A64_ZR, A64_X0, (uint32_t)(-sd)); return 3u;
                }
            }
        }
        // Call-3: CALL; MOVSXD_RR dst, RAX -> bl; sxtw xdst, w0
        if (dst1 == RAX || a64_reg_dead_next(i + 2u, n, ops, RAX)) {
            uint8_t xd = x64_to_a64_reg(dst1);
            if (xd != A64_SP) {
                emit_call();
                if (a64_is_32bit_only_consumer(i + 2u, n, ops, dst1)) {
                    if (xd != A64_X0) a.mov_rr(false, xd, A64_X0);
                } else {
                    a.sxtw64(xd, A64_X0);
                }
                return 2u;
            }
        }
    }

    // Call-4b (Wave 21): CALL; MOV_RR64/32 dst, RAX; TEST/CMP RAX, 0; JCC E/NE -> bl; mov xdst, x0; cbz/cbnz xdst, tgt
    if ((o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) && (o1.r2 & 15u) == RAX &&
        (o1.r1 & 15u) != RAX && i + 3u < c_e &&
        (ops[i + 2u].flags & 0x31u) == 0u && (ops[i + 3u].flags & 0x31u) == 0u &&
        ops[i + 3u].op == IR_JCC && (ops[i + 3u].r1 == 0x4u || ops[i + 3u].r1 == 0x5u)) {
        const IrOp& o2 = ops[i + 2u];
        uint32_t tgt = (uint32_t)ops[i + 3u].imm;
        uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
        bool c64 = (o1.op == IR_MOV_RR64) &&
                   ((o2.op == IR_TEST_RR64 && (o2.r1 & 15u) == RAX && (o2.r2 & 15u) == RAX) ||
                    (o2.op == IR_CMP_RI64 && (o2.r1 & 15u) == RAX && o2.imm == 0ULL));
        bool c32 = (o2.op == IR_TEST_RR32 && (o2.r1 & 15u) == RAX && (o2.r2 & 15u) == RAX) ||
                   (o2.op == IR_CMP_RI32 && (o2.r1 & 15u) == RAX && o2.imm == 0ULL);
        uint8_t xd = x64_to_a64_reg(o1.r1);
        if ((c64 || c32) && xd != A64_SP && dist <= 32000u && !next_reads_flags(i + 4u) &&
            a64_reg_dead_next(i + 4u, n, ops, RAX) &&
            tgt < n && a64_reg_dead_next(tgt, n, ops, RAX)) {
            emit_call();
            if (o1.op == IR_MOV_RR32 || xd != A64_X0) a.mov_rr(o1.op == IR_MOV_RR64, xd, A64_X0);
            if (ops[i + 3u].r1 == 0x4u) a.cbz(c64, xd, 0);
            else                        a.cbnz(c64, xd, 0);
            return 4u;
        }
    }

    // Call-4c / Call-7b / Call-7c (Wave 41/42): CALL; MOV_RR32 RAX, RAX [; TEST/CMP 0; JCC | CMP_RI]
    if (o1.op == IR_MOV_RR32 && (o1.r1 & 15u) == RAX && (o1.r2 & 15u) == RAX) {
        if (i + 3u < c_e && (ops[i + 2u].flags & 0x31u) == 0u && (ops[i + 3u].flags & 0x31u) == 0u &&
            ops[i + 3u].op == IR_JCC && (ops[i + 3u].r1 == 0x4u || ops[i + 3u].r1 == 0x5u)) {
            const IrOp& o2 = ops[i + 2u];
            uint32_t tgt = (uint32_t)ops[i + 3u].imm;
            uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
            bool c32 = (o2.op == IR_TEST_RR32 && (o2.r1 & 15u) == RAX && (o2.r2 & 15u) == RAX) ||
                       (o2.op == IR_CMP_RI32 && (o2.r1 & 15u) == RAX && o2.imm == 0ULL) ||
                       (o2.op == IR_TEST_RR64 && (o2.r1 & 15u) == RAX && (o2.r2 & 15u) == RAX) ||
                       (o2.op == IR_CMP_RI64 && (o2.r1 & 15u) == RAX && o2.imm == 0ULL);
            if (c32 && dist <= 32000u && !next_reads_flags(i + 4u) &&
                a64_reg_dead_next(i + 4u, n, ops, RAX) &&
                tgt < n && a64_reg_dead_next(tgt, n, ops, RAX)) {
                emit_call();
                if (ops[i + 3u].r1 == 0x4u) a.cbz(false, A64_X0, 0);
                else                        a.cbnz(false, A64_X0, 0);
                return 4u;
            }
        }
        if (i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
            const IrOp& o2 = ops[i + 2u];
            if (o2.op == IR_CMP_RI32 && (o2.r1 & 15u) == RAX &&
                a64_reg_dead_next(i + 3u, n, ops, RAX)) {
                int64_t sd = (int64_t)(int32_t)o2.imm;
                if (sd >= 0 && sd < 4096) {
                    emit_call(); a.subs_imm(false, A64_ZR, A64_X0, (uint32_t)sd); return 3u;
                }
                if (sd < 0 && sd > -4096) {
                    emit_call(); a.adds_imm(false, A64_ZR, A64_X0, (uint32_t)(-sd)); return 3u;
                }
            }
        }
        emit_call();
        a.mov_rr(false, A64_X9, A64_X0);
        return 2u;
    }

    // Call-4: CALL; MOV_RR64/32 dst, RAX -> bl; mov xdst/wdst, x0/w0 (0 mov if dst==RDI && 64b!)
    if ((o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) && (o1.r2 & 15u) == RAX &&
        (o1.r1 & 15u) != RAX && a64_reg_dead_next(i + 2u, n, ops, RAX)) {
        uint8_t xd = x64_to_a64_reg(o1.r1);
        if (xd != A64_SP) {
            emit_call();
            if (o1.op == IR_MOV_RR32 || xd != A64_X0) a.mov_rr(o1.op == IR_MOV_RR64, xd, A64_X0);
            return 2u;
        }
    }

    // Call-5b & Call-5c (Wave 21): CALL; ext_store [RBP, ext], RAX (64b); (MOV_RR dst, RAX | TEST/CMP RAX, 0; JCC E/NE)
    if (ext && ext->n > 0 && o1.op == IR_MOV_MR64 &&
        (o1.r1 & 15u) == RBP && (o1.r2 & 15u) == RAX && (int32_t)(int64_t)o1.imm < 0 &&
        i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
        int ei = ext->find((int32_t)(int64_t)o1.imm);
        if (ei >= 0) {
            uint8_t xe = ext->a64_reg[ei];
            const IrOp& o2 = ops[i + 2u];
            // Call-5b: CALL; ext_store xe, RAX; MOV_RR64/32 dst, RAX -> bl; mov xe, x0; mov xdst, x0
            if ((o2.op == IR_MOV_RR64 || o2.op == IR_MOV_RR32) && (o2.r2 & 15u) == RAX &&
                (o2.r1 & 15u) != RAX && a64_reg_dead_next(i + 3u, n, ops, RAX)) {
                uint8_t xd = x64_to_a64_reg(o2.r1);
                if (xd != A64_SP) {
                    emit_call();
                    a.mov_rr(true, xe, A64_X0);
                    if (o2.op == IR_MOV_RR32 || xd != A64_X0) a.mov_rr(o2.op == IR_MOV_RR64, xd, A64_X0);
                    return 3u;
                }
            }
            // Call-5c: CALL; ext_store xe, RAX; TEST/CMP RAX, 0; JCC E/NE -> bl; mov xe, x0; cbz/cbnz xe, tgt
            if (i + 3u < c_e && (ops[i + 3u].flags & 0x31u) == 0u &&
                ops[i + 3u].op == IR_JCC && (ops[i + 3u].r1 == 0x4u || ops[i + 3u].r1 == 0x5u)) {
                uint32_t tgt = (uint32_t)ops[i + 3u].imm;
                uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
                bool c64 = (o2.op == IR_TEST_RR64 && (o2.r1 & 15u) == RAX && (o2.r2 & 15u) == RAX) ||
                           (o2.op == IR_CMP_RI64 && (o2.r1 & 15u) == RAX && o2.imm == 0ULL);
                bool c32 = (o2.op == IR_TEST_RR32 && (o2.r1 & 15u) == RAX && (o2.r2 & 15u) == RAX) ||
                           (o2.op == IR_CMP_RI32 && (o2.r1 & 15u) == RAX && o2.imm == 0ULL);
                if ((c64 || c32) && dist <= 32000u && !next_reads_flags(i + 4u) &&
                    a64_reg_dead_next(i + 4u, n, ops, RAX) &&
                    tgt < n && a64_reg_dead_next(tgt, n, ops, RAX)) {
                    emit_call();
                    a.mov_rr(true, xe, A64_X0);
                    if (ops[i + 3u].r1 == 0x4u) a.cbz(c64, xe, 0);
                    else                        a.cbnz(c64, xe, 0);
                    return 4u;
                }
            }
            // Call-5d (Wave 42): CALL; ext_store64 xe, RAX; LEA dst, [RAX + disp] -> bl; mov xe, x0; add xdst, x0, #disp
            if (o2.op == IR_LEA && (o2.r2 & 15u) == RAX &&
                ((o2.r1 & 15u) == RAX || a64_reg_dead_next(i + 3u, n, ops, RAX))) {
                uint8_t xd = x64_to_a64_reg(o2.r1);
                if (xd != A64_SP) {
                    emit_call();
                    a.mov_rr(true, xe, A64_X0);
                    a.add_any_imm(true, xd, A64_X0, (int32_t)(int64_t)o2.imm);
                    return 3u;
                }
            }
            // Call-5e (Wave 42): CALL; ext_store64 xe, RAX; ext_load64 dst, same_ext -> bl; mov xe, x0 [; mov xdst, x0]
            if (o2.op == IR_MOV_RM64 && (o2.r2 & 15u) == RBP &&
                (int32_t)(int64_t)o2.imm == (int32_t)(int64_t)o1.imm &&
                ((o2.r1 & 15u) == RAX || a64_reg_dead_next(i + 3u, n, ops, RAX))) {
                uint8_t xd = x64_to_a64_reg(o2.r1);
                if (xd != A64_SP) {
                    emit_call();
                    a.mov_rr(true, xe, A64_X0);
                    if (xd != A64_X0) a.mov_rr(true, xd, A64_X0);
                    return 3u;
                }
            }
        }
    }

    // Call-5 & Call-6: CALL; STORE [base, disp], RAX (ext_store or mem store)
    if ((o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 || o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
        (o1.r2 & 15u) == RAX && (o1.r1 & 15u) != RAX && a64_reg_dead_next(i + 2u, n, ops, RAX)) {
        uint8_t base = o1.r1 & 15u, xb = x64_to_a64_reg(base);
        int32_t disp = (int32_t)(int64_t)o1.imm;
        if (ext && ext->n > 0 && xb == A64_FP && disp < 0) {
            int ei = ext->find(disp);
            if (ei >= 0) {
                uint8_t xe = ext->a64_reg[ei], k = ext->kind[ei];
                if (o1.op == IR_MOV_MR64) {
                    emit_call(); a.mov_rr(true, xe, A64_X0); return 2u;
                } else if (o1.op == IR_MOV_MR32) {
                    emit_call();
                    if      (k == 11u) a.bfi64_low32(xe, A64_X0);
                    else if (k == 2u)  a.sxtw64(xe, A64_X0);
                    else               a.mov_rr(false, xe, A64_X0);
                    return 2u;
                }
                return 0u;
            }
        }
        if (xb != A64_SP && xb != A64_X0) {
            uint8_t mb; int32_t mo; fix_fp_base(xb, disp, mb, mo);
            emit_call();
            if      (o1.op == IR_MOV_MR64) a.str64(A64_X0, mb, mo);
            else if (o1.op == IR_MOV_MR32) a.str32(A64_X0, mb, mo);
            else if (o1.op == IR_MOV_MR16) a.strh(A64_X0, mb, mo);
            else                           a.strb(A64_X0, mb, mo);
            return 2u;
        }
    }

    // Call-7: CALL; TEST/CMP RAX, 0; JCC E/NE -> bl; cbz/cbnz x0/w0, tgt
    if (i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u && ops[i + 2u].op == IR_JCC &&
        (ops[i + 2u].r1 == 0x4u || ops[i + 2u].r1 == 0x5u)) {
        uint32_t tgt = (uint32_t)ops[i + 2u].imm;
        uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
        bool c64 = (o1.op == IR_TEST_RR64 && (o1.r1 & 15u) == RAX && (o1.r2 & 15u) == RAX) ||
                   (o1.op == IR_CMP_RI64 && (o1.r1 & 15u) == RAX && o1.imm == 0ULL);
        bool c32 = (o1.op == IR_TEST_RR32 && (o1.r1 & 15u) == RAX && (o1.r2 & 15u) == RAX) ||
                   (o1.op == IR_CMP_RI32 && (o1.r1 & 15u) == RAX && o1.imm == 0ULL);
        if ((c64 || c32) && dist <= 32000u && !next_reads_flags(i + 3u) &&
            a64_reg_dead_next(i + 3u, n, ops, RAX) &&
            tgt < n && a64_reg_dead_next(tgt, n, ops, RAX)) {
            emit_call();
            if (ops[i + 2u].r1 == 0x4u) a.cbz(c64, A64_X0, 0);
            else                        a.cbnz(c64, A64_X0, 0);
            return 3u;
        }
    }
    // Call-7c (Wave 42): CALL; CMP_RI32/64 RAX, imm -> bl; cmp w0/x0, #imm (when RAX dead after CMP)
    if ((o1.op == IR_CMP_RI32 || o1.op == IR_CMP_RI64) && (o1.r1 & 15u) == RAX &&
        a64_reg_dead_next(i + 2u, n, ops, RAX)) {
        int64_t sd = (int64_t)(int32_t)o1.imm;
        bool op64 = (o1.op == IR_CMP_RI64);
        if (sd >= 0 && sd < 4096) {
            emit_call(); a.subs_imm(op64, A64_ZR, A64_X0, (uint32_t)sd); return 2u;
        }
        if (sd < 0 && sd > -4096) {
            emit_call(); a.adds_imm(op64, A64_ZR, A64_X0, (uint32_t)(-sd)); return 2u;
        }
    }
    return 0u;
}

__device__ __noinline__ uint32_t try_emit_ext_fuse_arm64(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* __restrict__ ops, Arm64Asm& a,
    uint32_t sp_fsz, const A64ExtRegs* ext)
{
    if (!ext || ext->n <= 0 || i + 1u >= c_e) return 0u;
    const IrOp& o0 = ops[i];
    const IrOp& o1 = ops[i + 1u];
    if ((o0.flags & 0x30u) != 0u || (o1.flags & 0x31u) != 0u) return 0u;

    auto fix_fp_base = [&](uint8_t base, int32_t off, uint8_t& out_base, int32_t& out_off) {
        if (sp_fsz > 0u && base == A64_FP && off < -256) {
            int32_t soff = (int32_t)sp_fsz + off;
            if (soff >= 0) { out_base = A64_SP; out_off = soff; return; }
        }
        out_base = base;
        out_off  = off;
    };

    auto next_reads_flags = [&](uint32_t after_idx) -> bool {
        while (after_idx < n && ops[after_idx].op == IR_NOP) after_idx++;
        if (after_idx >= n) return false;
        uint8_t nop = ops[after_idx].op;
        return (nop == IR_JCC || nop == IR_SETCC);
    };

    // Case 1: Clean ext-load into tmp, consumed immediately by o1 (with tmp dead after o1)
    if ((o0.r2 & 15u) == RBP && (int32_t)(int64_t)o0.imm < 0) {
        int ei = ext->find((int32_t)(int64_t)o0.imm);
        if (ei >= 0) {
            uint8_t k = ext->kind[ei];
            // 1a2. Wave 38 3-op: MOVZX_RM8/16 tmp, [rbp, ext]; CMP_RI32/64 tmp, 0x80/0x7F/0x8000/0x7FFF; JCC
            // -> 1-insn TBZ/TBNZ w_ext, #7/#15 (valid for ALL ext->kind including kind==11u mixed slots!)
            if ((o0.op == IR_MOVZX_RM8 || o0.op == IR_MOVZX_RM16) && i + 2u < c_e &&
                (ops[i + 2u].flags & 0x31u) == 0u && ops[i + 2u].op == IR_JCC) {
                uint8_t tmp8 = o0.r1 & 15u;
                if ((o1.op == IR_CMP_RI32 || o1.op == IR_CMP_RI64) && (o1.r1 & 15u) == tmp8) {
                    uint8_t bit = (o0.op == IR_MOVZX_RM8) ? 7u : 15u;
                    uint64_t hi = 1ULL << bit;
                    uint64_t lo = hi - 1ULL;
                    uint8_t cc = ops[i + 2u].r1;
                    bool is_tbz  = (o1.imm == hi && (cc == CC_L  || cc == CC_B))  || (o1.imm == lo && (cc == CC_LE || cc == CC_BE));
                    bool is_tbnz = (o1.imm == hi && (cc == CC_GE || cc == CC_AE)) || (o1.imm == lo && (cc == CC_G  || cc == CC_A));
                    uint32_t tgt = (uint32_t)ops[i + 2u].imm;
                    uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
                    if ((is_tbz || is_tbnz) && dist <= 1200u && !next_reads_flags(i + 3u) &&
                        a64_reg_dead_next(i + 3u, n, ops, tmp8) &&
                        tgt < n && a64_reg_dead_next(tgt, n, ops, tmp8)) {
                        if (is_tbz) a.tbz(ext->a64_reg[ei], bit, 0);
                        else        a.tbnz(ext->a64_reg[ei], bit, 0);
                        return 3u;
                    }
                }
            }
            bool is64_val = (o0.op == IR_MOV_RM64 && (k == 1u || k == 11u)) ||
                            (o0.op == IR_MOVSXD_RM && k == 2u) ||
                            (o0.op == IR_MOVSX_RM8 && k == 6u) ||
                            (o0.op == IR_MOVSX_RM16 && k == 9u);
            bool is32_val = (o0.op == IR_MOV_RM32 && (k == 3u || k == 4u || k == 11u || k == 12u)) ||
                            (o0.op == IR_MOVSXD_RM && (k == 2u || k == 11u || k == 12u)) ||
                            (o0.op == IR_MOVZX_RM8 && (k == 5u || k == 13u)) ||
                            (o0.op == IR_MOVZX_RM16 && (k == 8u || k == 14u));
            if (is64_val || is32_val) {
                uint8_t tmp = o0.r1 & 15u;
                uint8_t xe = ext->a64_reg[ei];
                // 1a. 3-op: ext_load tmp; TEST/CMP tmp, 0; JCC E/NE -> 1-insn CBZ/CBNZ x_ext
                if (i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u && ops[i + 2u].op == IR_JCC &&
                    (ops[i + 2u].r1 == 0x4u || ops[i + 2u].r1 == 0x5u)) {
                    uint32_t tgt = (uint32_t)ops[i + 2u].imm;
                    uint32_t dist = (tgt > i) ? (tgt - i) : (i - tgt);
                    bool c64 = (o1.op == IR_TEST_RR64 && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) == tmp) ||
                               (o1.op == IR_CMP_RI64 && (o1.r1 & 15u) == tmp && o1.imm == 0ULL);
                    bool c32 = (o1.op == IR_TEST_RR32 && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) == tmp) ||
                               (o1.op == IR_CMP_RI32 && (o1.r1 & 15u) == tmp && o1.imm == 0ULL);
                    bool c64_sxd = (c64 && o0.op == IR_MOVSXD_RM && is32_val);
                    if (dist <= 32000u && (c32 || (c64 && is64_val) || c64_sxd) && !next_reads_flags(i + 3u) &&
                        a64_reg_dead_next(i + 3u, n, ops, tmp) &&
                        tgt < n && a64_reg_dead_next(tgt, n, ops, tmp)) {
                        bool sf_cbz = (c64 && is64_val);
                        if (ops[i + 2u].r1 == 0x4u) a.cbz(sf_cbz, xe, 0);
                        else                        a.cbnz(sf_cbz, xe, 0);
                        return 3u;
                    }
                }
                // 1b2. Wave 17 3-op/4-op: Dual-Ext load t1, xe1; ext_load t2, xe2; CMP_RR/TEST_RR/ALU_RR (t1, t2)
                if (i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u &&
                    (o1.r2 & 15u) == RBP && (int32_t)(int64_t)o1.imm < 0 && (o1.r1 & 15u) != tmp) {
                    int ei2 = ext->find((int32_t)(int64_t)o1.imm);
                    if (ei2 >= 0) {
                        uint8_t k2 = ext->kind[ei2];
                        bool is64_2 = (o1.op == IR_MOV_RM64 && (k2 == 1u || k2 == 11u)) ||
                                      (o1.op == IR_MOVSXD_RM && k2 == 2u) ||
                                      (o1.op == IR_MOVSX_RM8 && k2 == 6u) ||
                                      (o1.op == IR_MOVSX_RM16 && k2 == 9u);
                        bool is32_2 = (o1.op == IR_MOV_RM32 && (k2 == 3u || k2 == 4u || k2 == 11u || k2 == 12u)) ||
                                      (o1.op == IR_MOVSXD_RM && (k2 == 2u || k2 == 11u || k2 == 12u)) ||
                                      (o1.op == IR_MOVZX_RM8 && (k2 == 5u || k2 == 13u)) ||
                                      (o1.op == IR_MOVZX_RM16 && (k2 == 8u || k2 == 14u));
                        if (is64_2 || is32_2) {
                            uint8_t tmp2 = o1.r1 & 15u;
                            uint8_t xe2 = ext->a64_reg[ei2];
                            const IrOp& o2 = ops[i + 2u];
                            // Dual-ext CMP_RR / TEST_RR -> 1 instruction!
                            if (o2.op == IR_CMP_RR64 || o2.op == IR_CMP_RR32 || o2.op == IR_TEST_RR64 || o2.op == IR_TEST_RR32) {
                                bool op64 = (o2.op == IR_CMP_RR64 || o2.op == IR_TEST_RR64);
                                uint8_t a1 = o2.r1 & 15u, a2 = o2.r2 & 15u;
                                bool match_pair = (a1 == tmp && a2 == tmp2) || (a1 == tmp2 && a2 == tmp);
                                if (match_pair && (!op64 || (is64_val && is64_2)) &&
                                    a64_reg_dead_next(i + 3u, n, ops, tmp) &&
                                    a64_reg_dead_next(i + 3u, n, ops, tmp2)) {
                                    uint8_t xr1 = (a1 == tmp) ? xe : xe2;
                                    uint8_t xr2 = (a2 == tmp) ? xe : xe2;
                                    if (o2.op == IR_CMP_RR64 || o2.op == IR_CMP_RR32) a.subs_rr(op64, A64_ZR, xr1, xr2);
                                    else                                              a.ands_rr(op64, A64_ZR, xr1, xr2);
                                    return 3u;
                                }
                            }
                            // Dual-ext ALU_RR -> 1 instruction (and optional 4-op ext_store -> 1 instruction)!
                            bool alu64 = false, alu_r2 = false, alu_cl = false;
                            if (a64_is_alu3_op(o2.op, alu64, alu_r2, alu_cl) && alu_r2 &&
                                (!alu64 || (is64_val && is64_2))) {
                                uint8_t a1 = o2.r1 & 15u, a2 = o2.r2 & 15u;
                                bool match_pair = (a1 == tmp && a2 == tmp2) || (a1 == tmp2 && a2 == tmp);
                                if (match_pair) {
                                    uint8_t xn = (a1 == tmp) ? xe : xe2;
                                    uint8_t xm = (a2 == tmp) ? xe : xe2;
                                    uint8_t dead_other = (a1 == tmp) ? tmp2 : tmp;
                                    // 4-op: ext1; ext2; ALU; ext_store [RBP, ext3] -> 1 insn!
                                    if (i + 3u < c_e && (ops[i + 3u].flags & 0x31u) == 0u &&
                                        !next_reads_flags(i + 4u)) {
                                        const IrOp& o3 = ops[i + 3u];
                                        if ((o3.r1 & 15u) == RBP && (o3.r2 & 15u) == a1 && (int32_t)(int64_t)o3.imm < 0 &&
                                            a64_reg_dead_next(i + 4u, n, ops, tmp) &&
                                            a64_reg_dead_next(i + 4u, n, ops, tmp2)) {
                                            int ei3 = ext->find((int32_t)(int64_t)o3.imm);
                                            if (ei3 >= 0) {
                                                uint8_t k3 = ext->kind[ei3];
                                                bool m3 = (alu64 && o3.op == IR_MOV_MR64) ||
                                                          (!alu64 && o3.op == IR_MOV_MR32 && (k3 == 3u || k3 == 4u || k3 == 12u));
                                                if (m3) {
                                                    a64_emit_alu3(o2, ext->a64_reg[ei3], xn, xm, a);
                                                    return 4u;
                                                }
                                            }
                                        }
                                    }
                                    // 3-op: ext1; ext2; ALU -> 1 insn!
                                    uint8_t xd = x64_to_a64_reg(a1);
                                    if (xd != A64_SP && !next_reads_flags(i + 3u) &&
                                        a64_reg_dead_next(i + 3u, n, ops, dead_other)) {
                                        a64_emit_alu3(o2, xd, xn, xm, a);
                                        return 3u;
                                    }
                                }
                            }
                        }
                    }
                }
                // 1b. 2-op: ext_load tmp; CMP_RR / TEST_RR using tmp
                if (o1.op == IR_CMP_RR64 || o1.op == IR_CMP_RR32 || o1.op == IR_TEST_RR64 || o1.op == IR_TEST_RR32) {
                    bool op64 = (o1.op == IR_CMP_RR64 || o1.op == IR_TEST_RR64);
                    if ((!op64 || is64_val) && ((o1.r1 & 15u) == tmp || (o1.r2 & 15u) == tmp) &&
                        a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                        uint8_t xr1 = ((o1.r1 & 15u) == tmp) ? xe : x64_to_a64_reg(o1.r1);
                        uint8_t xr2 = ((o1.r2 & 15u) == tmp) ? xe : x64_to_a64_reg(o1.r2);
                        if (xr1 != A64_SP && xr2 != A64_SP) {
                            if (o1.op == IR_CMP_RR64 || o1.op == IR_CMP_RR32) a.subs_rr(op64, A64_ZR, xr1, xr2);
                            else                                              a.ands_rr(op64, A64_ZR, xr1, xr2);
                            return 2u;
                        }
                    }
                }
                // 1c. 2-op: ext_load tmp; CMP_RI tmp, imm
                if ((o1.op == IR_CMP_RI64 || o1.op == IR_CMP_RI32) && (o1.r1 & 15u) == tmp &&
                    (o1.op == IR_CMP_RI32 || is64_val) && a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                    bool op64 = (o1.op == IR_CMP_RI64);
                    int64_t sd = (int64_t)(int32_t)o1.imm;
                    if (sd >= 0 && sd < 4096) { a.subs_imm(op64, A64_ZR, xe, (uint32_t)sd); return 2u; }
                    if (sd < 0 && sd > -4096) { a.adds_imm(op64, A64_ZR, xe, (uint32_t)(-sd)); return 2u; }
                }
                // 1d. 2-op/3-op: ext_load tmp; ALU_RR dst, tmp (dst != tmp) [; LOAD/STORE [dst+0] for ADD_RR64]
                if ((o1.op == IR_ADD_RR64 || o1.op == IR_SUB_RR64 || o1.op == IR_AND_RR64 ||
                     o1.op == IR_OR_RR64  || o1.op == IR_XOR_RR64 || o1.op == IR_IMUL_RR64 ||
                     o1.op == IR_ADD_RR32 || o1.op == IR_SUB_RR32 || o1.op == IR_AND_RR32 ||
                     o1.op == IR_OR_RR32  || o1.op == IR_XOR_RR32 || o1.op == IR_IMUL_RR32) &&
                    (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp) {
                    bool op64 = (o1.op == IR_ADD_RR64 || o1.op == IR_SUB_RR64 || o1.op == IR_AND_RR64 ||
                                 o1.op == IR_OR_RR64  || o1.op == IR_XOR_RR64 || o1.op == IR_IMUL_RR64);
                    uint8_t dst = o1.r1 & 15u;
                    uint8_t xd = x64_to_a64_reg(dst);
                    if ((!op64 || is64_val) && xd != A64_SP) {
                        // Wave 39 3-op: ext_load64 tmp, xe; ADD_RR64 dst, tmp; LOAD/STORE [dst+0] -> 1-insn ldr/str [dst, xe]
                        if (o1.op == IR_ADD_RR64 && i + 2u < c_e && !next_reads_flags(i + 3u) &&
                            a64_reg_dead_next(i + 3u, n, ops, tmp)) {
                            const IrOp& o2 = ops[i + 2u];
                            if ((o2.flags & 0x31u) == 0u && o2.imm == 0ULL) {
                                uint32_t enc = 0u;
                                uint8_t xt = A64_SP;
                                bool is_st = (o2.op == IR_MOV_MR64 || o2.op == IR_MOV_MR32 ||
                                              o2.op == IR_MOV_MR16 || o2.op == IR_MOV_MR8);
                                if (is_st) {
                                    if ((o2.r1 & 15u) == dst && (o2.r2 & 15u) != dst && (o2.r2 & 15u) != tmp &&
                                        a64_reg_dead_next(i + 3u, n, ops, dst)) {
                                        xt = x64_to_a64_reg(o2.r2);
                                        if      (o2.op == IR_MOV_MR64) enc = 0xF8206800u;
                                        else if (o2.op == IR_MOV_MR32) enc = 0xB8206800u;
                                        else if (o2.op == IR_MOV_MR16) enc = 0x78206800u;
                                        else                           enc = 0x38206800u;
                                    }
                                } else if ((o2.r2 & 15u) == dst) {
                                    uint8_t dst2 = o2.r1 & 15u;
                                    if (dst2 == dst || a64_reg_dead_next(i + 3u, n, ops, dst)) {
                                        xt = x64_to_a64_reg(dst2);
                                        if      (o2.op == IR_MOV_RM64)   enc = 0xF8606800u;
                                        else if (o2.op == IR_MOV_RM32)   enc = 0xB8606800u;
                                        else if (o2.op == IR_MOVSXD_RM)  enc = 0xB8A06800u;
                                        else if (o2.op == IR_MOVZX_RM16) enc = 0x78606800u;
                                        else if (o2.op == IR_MOVSX_RM16) enc = 0x78A06800u;
                                        else if (o2.op == IR_MOVZX_RM8)  enc = 0x38606800u;
                                        else if (o2.op == IR_MOVSX_RM8)  enc = 0x38A06800u;
                                    }
                                }
                                if (enc != 0u && xt != A64_SP) {
                                    a.emit32(enc | ((uint32_t)(xe & 31u) << 16) | ((uint32_t)(xd & 31u) << 5) | (uint32_t)(xt & 31u));
                                    return 3u;
                                }
                            }
                        }
                        // Wave 40 3-op: ext_load tmp, xe; ALU_RR dst, tmp; ext_store [RBP, -ext2], dst -> 1-insn alu3(xe2, xd, xe)
                        if (i + 2u < c_e && !next_reads_flags(i + 3u) &&
                            a64_reg_dead_next(i + 3u, n, ops, tmp)) {
                            const IrOp& o2 = ops[i + 2u];
                            if ((o2.flags & 0x31u) == 0u &&
                                (o2.op == IR_MOV_MR64 || o2.op == IR_MOV_MR32) &&
                                (o2.r1 & 15u) == RBP && (int32_t)(int64_t)o2.imm < 0 &&
                                (o2.r2 & 15u) == dst) {
                                int ei2 = ext->find((int32_t)(int64_t)o2.imm);
                                if (ei2 >= 0) {
                                    uint8_t k2 = ext->kind[ei2];
                                    bool st_ok = (op64 && o2.op == IR_MOV_MR64) ||
                                                 (!op64 && o2.op == IR_MOV_MR32 && (k2 == 3u || k2 == 4u || k2 == 12u)) ||
                                                 (!op64 && o2.op == IR_MOV_MR64 && (k2 == 1u || k2 == 2u || k2 == 11u));
                                    if (st_ok && a64_reg_dead_next(i + 3u, n, ops, dst)) {
                                        a64_emit_alu3(o1, ext->a64_reg[ei2], xd, xe, a);
                                        return 3u;
                                    }
                                }
                            }
                        }
                        if (!next_reads_flags(i + 2u) && a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                            a64_emit_alu3(o1, xd, xd, xe, a);
                            return 2u;
                        }
                    }
                }
                // 1e. 2-op: ext_load tmp (64-bit ptr); LOAD dst, [tmp + disp]
                if (is64_val && (o1.op == IR_MOV_RM64 || o1.op == IR_MOV_RM32 || o1.op == IR_MOVSXD_RM ||
                                 o1.op == IR_MOVZX_RM16 || o1.op == IR_MOVSX_RM16 ||
                                 o1.op == IR_MOVZX_RM8 || o1.op == IR_MOVSX_RM8) &&
                    (o1.r2 & 15u) == tmp) {
                    uint8_t dst = o1.r1 & 15u, xd = x64_to_a64_reg(dst);
                    int32_t d1 = (int32_t)(int64_t)o1.imm;
                    if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                        if      (o1.op == IR_MOV_RM64)   a.ldr64(xd, xe, d1);
                        else if (o1.op == IR_MOV_RM32)   a.ldr32(xd, xe, d1);
                        else if (o1.op == IR_MOVSXD_RM)  a.ldrsw(xd, xe, d1);
                        else if (o1.op == IR_MOVZX_RM16) a.ldrh(xd, xe, d1);
                        else if (o1.op == IR_MOVSX_RM16) a.ldrsh64(xd, xe, d1);
                        else if (o1.op == IR_MOVZX_RM8)  a.ldrb(xd, xe, d1);
                        else                             a.ldrsb64(xd, xe, d1);
                        return 2u;
                    }
                }
                // 1f. 2-op: ext_load tmp (64-bit ptr); STORE [tmp + disp], val
                if (is64_val && (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 ||
                                 o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
                    (o1.r1 & 15u) == tmp && (o1.r2 & 15u) != tmp &&
                    a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                    uint8_t xv = x64_to_a64_reg(o1.r2);
                    int32_t d1 = (int32_t)(int64_t)o1.imm;
                    if (xv != A64_SP) {
                        if      (o1.op == IR_MOV_MR64) a.str64(xv, xe, d1);
                        else if (o1.op == IR_MOV_MR32) a.str32(xv, xe, d1);
                        else if (o1.op == IR_MOV_MR16) a.strh(xv, xe, d1);
                        else                           a.strb(xv, xe, d1);
                        return 2u;
                    }
                }
                // 1f-fp (Wave 43): ext_load64 tmp, xe; FP scalar load/store [tmp + disp] -> ldr/str d/s, [xe, disp]
                if (is64_val && (((o1.op == IR_MOVSD_XM || o1.op == IR_MOVSS_XM) && (o1.r2 & 15u) == tmp) ||
                                 ((o1.op == IR_MOVSD_MX || o1.op == IR_MOVSS_MX) && (o1.r1 & 15u) == tmp)) &&
                    a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                    int32_t d1 = (int32_t)(int64_t)o1.imm;
                    if      (o1.op == IR_MOVSD_XM) a.ldr_d(o1.r1 & 15u, xe, d1);
                    else if (o1.op == IR_MOVSS_XM) a.ldr_s(o1.r1 & 15u, xe, d1);
                    else if (o1.op == IR_MOVSD_MX) a.str_d(o1.r2 & 15u, xe, d1);
                    else                           a.str_s(o1.r2 & 15u, xe, d1);
                    return 2u;
                }
                // 1h-postinc (Wave 43): ext_load tmp, xe; MOV_RR dst, tmp; ADD/SUB_RI tmp, imm; ext_store xe, tmp -> mov dst, xe; add/sub xe, xe, #imm
                if ((o0.op == IR_MOV_RM64 || o0.op == IR_MOV_RM32) &&
                    (o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) && (o1.r2 & 15u) == tmp &&
                    (o1.op == IR_MOV_RR32 || is64_val || o0.op == IR_MOV_RM32) &&
                    i + 3u < c_e && (ops[i + 2u].flags & 0x31u) == 0u && (ops[i + 3u].flags & 0x31u) == 0u) {
                    uint8_t dst = o1.r1 & 15u;
                    uint8_t xd = x64_to_a64_reg(dst);
                    const IrOp& o2 = ops[i + 2u];
                    const IrOp& o3 = ops[i + 3u];
                    bool o2_add = (o2.op == IR_ADD_RI64 || o2.op == IR_SUB_RI64 ||
                                   o2.op == IR_ADD_RI32 || o2.op == IR_SUB_RI32);
                    int32_t imm2 = (int32_t)(int64_t)o2.imm;
                    if (dst != tmp && xd != A64_SP && o2_add && (o2.r1 & 15u) == tmp &&
                        imm2 != (-2147483647 - 1) &&
                        (o3.r1 & 15u) == RBP && (o3.r2 & 15u) == tmp &&
                        (int32_t)(int64_t)o3.imm == (int32_t)(int64_t)o0.imm &&
                        !next_reads_flags(i + 4u) && a64_reg_dead_next(i + 4u, n, ops, tmp)) {
                        bool ok64 = (o3.op == IR_MOV_MR64 && is64_val && (o2.op == IR_ADD_RI64 || o2.op == IR_SUB_RI64));
                        bool ok32 = (o3.op == IR_MOV_MR32 && (k == 3u || k == 4u || k == 12u));
                        if (ok64 || ok32) {
                            int32_t delta = (o2.op == IR_SUB_RI64 || o2.op == IR_SUB_RI32) ? -imm2 : imm2;
                            a.mov_rr(o0.op == IR_MOV_RM64 && o1.op == IR_MOV_RR64, xd, xe);
                            a.add_any_imm(ok64, xe, xe, delta);
                            return 4u;
                        }
                    }
                }
                // 1h. Wave 10C/42 2-op & 3-op: ext_load tmp, xext; MOV_RR64/32 dst, tmp [; ALU/MEM using dst]
                if ((o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) && (o1.r2 & 15u) == tmp &&
                    (o1.op == IR_MOV_RR32 || is64_val)) {
                    uint8_t dst = o1.r1 & 15u;
                    uint8_t xd = x64_to_a64_reg(dst);
                    if (xd != A64_SP && i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
                        const IrOp& o2 = ops[i + 2u];
                        bool alu64 = false, alu_r2 = false, alu_cl = false;
                        if (a64_is_alu3_op(o2.op, alu64, alu_r2, alu_cl) && (o2.r1 & 15u) == dst &&
                            (!alu64 || (o1.op == IR_MOV_RR64 && is64_val)) &&
                            !next_reads_flags(i + 3u) &&
                            (dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                            uint8_t xm = 0u;
                            bool ok_m = true;
                            if (alu_r2) {
                                uint8_t r2 = o2.r2 & 15u;
                                if (r2 == tmp && dst != tmp) ok_m = false;
                                else xm = (r2 == dst) ? xe : x64_to_a64_reg(r2);
                            } else if (alu_cl) {
                                if (RCX == tmp && dst != tmp) ok_m = false;
                                else xm = (RCX == dst) ? xe : x64_to_a64_reg(RCX);
                            }
                            if (ok_m && ((!alu_r2 && !alu_cl) || xm != A64_SP)) {
                                a64_emit_alu3(o2, xd, xe, xm, a);
                                return 3u;
                            }
                        }
                        if (o1.op == IR_MOV_RR64 && is64_val && dst != RSP && dst != RBP) {
                            int32_t d2 = (int32_t)(int64_t)o2.imm;
                            if ((o2.r2 & 15u) == dst &&
                                (o2.op == IR_MOV_RM64 || o2.op == IR_MOV_RM32 || o2.op == IR_MOVSXD_RM ||
                                 o2.op == IR_MOVZX_RM16 || o2.op == IR_MOVSX_RM16 ||
                                 o2.op == IR_MOVZX_RM8 || o2.op == IR_MOVSX_RM8)) {
                                uint8_t dst2 = o2.r1 & 15u, xd2 = x64_to_a64_reg(dst2);
                                if (xd2 != A64_SP &&
                                    (dst2 == dst || a64_reg_dead_next(i + 3u, n, ops, dst)) &&
                                    (dst2 == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                                    if      (o2.op == IR_MOV_RM64)   a.ldr64(xd2, xe, d2);
                                    else if (o2.op == IR_MOV_RM32)   a.ldr32(xd2, xe, d2);
                                    else if (o2.op == IR_MOVSXD_RM)  a.ldrsw(xd2, xe, d2);
                                    else if (o2.op == IR_MOVZX_RM16) a.ldrh(xd2, xe, d2);
                                    else if (o2.op == IR_MOVSX_RM16) a.ldrsh64(xd2, xe, d2);
                                    else if (o2.op == IR_MOVZX_RM8)  a.ldrb(xd2, xe, d2);
                                    else                             a.ldrsb64(xd2, xe, d2);
                                    return 3u;
                                }
                            }
                            if ((o2.r1 & 15u) == dst && (o2.r2 & 15u) != dst && (o2.r2 & 15u) != tmp &&
                                (o2.op == IR_MOV_MR64 || o2.op == IR_MOV_MR32 || o2.op == IR_MOV_MR16 || o2.op == IR_MOV_MR8) &&
                                a64_reg_dead_next(i + 3u, n, ops, dst) &&
                                (dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                                uint8_t xv = x64_to_a64_reg(o2.r2);
                                if (xv != A64_SP) {
                                    if      (o2.op == IR_MOV_MR64) a.str64(xv, xe, d2);
                                    else if (o2.op == IR_MOV_MR32) a.str32(xv, xe, d2);
                                    else if (o2.op == IR_MOV_MR16) a.strh(xv, xe, d2);
                                    else                           a.strb(xv, xe, d2);
                                    return 3u;
                                }
                            }
                        }
                    }
                    if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                        a.mov_rr(o1.op == IR_MOV_RR64, xd, xe);
                        return 2u;
                    }
                }
                // 1k. Wave 10D 2-op: ext_load tmp, xe1; ext_store [rbp, ext2], tmp -> mov xe2, xe1
                if ((o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32) &&
                    (o1.r1 & 15u) == RBP && (o1.r2 & 15u) == tmp && (int32_t)(int64_t)o1.imm < 0 &&
                    a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                    int ei2 = ext->find((int32_t)(int64_t)o1.imm);
                    if (ei2 >= 0) {
                        uint8_t k2 = ext->kind[ei2];
                        bool ok64 = (o1.op == IR_MOV_MR64 && is64_val);
                        bool ok32 = (o1.op == IR_MOV_MR32 && (k2 == 3u || k2 == 4u || k2 == 12u));
                        if (ok64 || ok32) {
                            a.mov_rr(ok64, ext->a64_reg[ei2], xe);
                            return 2u;
                        }
                    }
                }
                // 1l. Wave 12A 2-op: ext_load tmp, xe; STORE [base + disp], tmp (non-ext) -> str* xe, [base, disp]
                if ((o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 ||
                     o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
                    (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp &&
                    (o1.op != IR_MOV_MR64 || is64_val) &&
                    a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                    uint8_t base = o1.r1 & 15u, xb = x64_to_a64_reg(base);
                    int32_t d1 = (int32_t)(int64_t)o1.imm;
                    bool is_ext_dst = (xb == A64_FP && d1 < 0 && ext->find(d1) >= 0);
                    if (!is_ext_dst) {
                        uint8_t mb; int32_t mo; fix_fp_base(xb, d1, mb, mo);
                        if      (o1.op == IR_MOV_MR64) a.str64(xe, mb, mo);
                        else if (o1.op == IR_MOV_MR32) a.str32(xe, mb, mo);
                        else if (o1.op == IR_MOV_MR16) a.strh(xe, mb, mo);
                        else                           a.strb(xe, mb, mo);
                        return 2u;
                    }
                }
                // 1m. Wave 12A 2-op: ext_load tmp, xe; MOVSXD/SX/ZX dst, tmp -> sxtw/sxtb/sxth/uxtb/uxth xdst, xe
                if ((o1.op == IR_MOVSXD_RR || o1.op == IR_MOVSX_RR8 || o1.op == IR_MOVZX_RR8 ||
                     o1.op == IR_MOVSX_RR16 || o1.op == IR_MOVZX_RR16) &&
                    (o1.r2 & 15u) == tmp) {
                    uint8_t dst = o1.r1 & 15u, xd = x64_to_a64_reg(dst);
                    // Wave 23 4-op: ext_load32 tmp, xe; MOVSXD_RR tmp, tmp; ADD/SUB_RI64/LEA tmp, imm; ext_store32 [rbp, ext2], tmp
                    if (is32_val && o1.op == IR_MOVSXD_RR && dst == tmp && i + 3u < c_e &&
                        (ops[i + 2u].flags & 0x31u) == 0u && (ops[i + 3u].flags & 0x31u) == 0u) {
                        const IrOp& o2 = ops[i + 2u];
                        const IrOp& o3 = ops[i + 3u];
                        bool o2_inc = ((o2.op == IR_ADD_RI64 || o2.op == IR_SUB_RI64) && (o2.r1 & 15u) == tmp) ||
                                      (o2.op == IR_LEA && (o2.r1 & 15u) == tmp && (o2.r2 & 15u) == tmp);
                        if (o2_inc && o3.op == IR_MOV_MR32 && (o3.r1 & 15u) == RBP && (o3.r2 & 15u) == tmp &&
                            (int32_t)(int64_t)o3.imm < 0 && !next_reads_flags(i + 4u) &&
                            a64_reg_dead_next(i + 4u, n, ops, tmp)) {
                            int32_t imm = (int32_t)(int64_t)o2.imm;
                            if (imm != (-2147483647 - 1)) {
                                if (o2.op == IR_SUB_RI64) imm = -imm;
                                int ei2 = ext->find((int32_t)(int64_t)o3.imm);
                                if (ei2 >= 0) {
                                    uint8_t k2 = ext->kind[ei2];
                                    if (k2 == 3u || k2 == 4u || k2 == 12u) {
                                        a.add_any_imm(false, ext->a64_reg[ei2], xe, imm);
                                        return 4u;
                                    } else if (k2 == 11u) {
                                        a.add_any_imm(false, A64_IP0, xe, imm);
                                        a.bfi64_low32(ext->a64_reg[ei2], A64_IP0);
                                        return 4u;
                                    }
                                }
                            }
                        }
                    }
                    // Wave 23 3-op: ext_load tmp, xe; MOVZX/SX_RR8/16 tmp, tmp; CMP_RR32 other, tmp -> 1-insn CMP Wother, Wxe, <ext>!
                    if (o1.op != IR_MOVSXD_RR && dst == tmp && i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
                        const IrOp& o2 = ops[i + 2u];
                        if (o2.op == IR_CMP_RR32 && (o2.r2 & 15u) == tmp && (o2.r1 & 15u) != tmp &&
                            a64_reg_dead_next(i + 3u, n, ops, tmp)) {
                            uint8_t xr1 = x64_to_a64_reg(o2.r1);
                            if (xr1 != A64_SP) {
                                uint8_t opt = (o1.op == IR_MOVZX_RR8) ? 0u : (o1.op == IR_MOVZX_RR16 ? 1u : (o1.op == IR_MOVSX_RR8 ? 4u : 5u));
                                a.subs_ext32(A64_ZR, xr1, xe, opt);
                                return 3u;
                            }
                        }
                    }
                    if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                        if (o1.op == IR_MOVSXD_RR) {
                            if (a64_is_32bit_only_consumer(i + 2u, n, ops, dst)) a.mov_rr(false, xd, xe);
                            else a.sxtw64(xd, xe);
                        } else if (o1.op == IR_MOVSX_RR8)  a.sxtb64(xd, xe);
                        else if   (o1.op == IR_MOVZX_RR8)  a.uxtb32(xd, xe);
                        else if   (o1.op == IR_MOVSX_RR16) a.sxth64(xd, xe);
                        else                               a.uxth32(xd, xe);
                        return 2u;
                    }
                }
                // 1p. Wave 22 4-op: ext_load tmp, xe; ADD/SUB_RI64/LEA tmp, imm; ext_store [rbp, same_ext], tmp; LOAD dst, [tmp]
                // -> 1-insn pre-indexed `ldr* xdst, [xe, #imm]!` (for -256..255, xdst != xe) or 2-insn `add xe, xe, #imm; ldr* xdst, [xe]`!
                if (is64_val && (k == 1u || k == 11u) && i + 3u < c_e &&
                    (ops[i + 2u].flags & 0x31u) == 0u && (ops[i + 3u].flags & 0x31u) == 0u) {
                    const IrOp& o2 = ops[i + 2u];
                    const IrOp& o3 = ops[i + 3u];
                    bool o1_inc = ((o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64) && (o1.r1 & 15u) == tmp) ||
                                  (o1.op == IR_LEA && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) == tmp);
                    if (o1_inc && o2.op == IR_MOV_MR64 && (o2.r1 & 15u) == RBP && (o2.r2 & 15u) == tmp &&
                        (int32_t)(int64_t)o2.imm == (int32_t)(int64_t)o0.imm &&
                        (o3.op == IR_MOV_RM64 || o3.op == IR_MOV_RM32 || o3.op == IR_MOVSXD_RM ||
                         o3.op == IR_MOVZX_RM16 || o3.op == IR_MOVSX_RM16 ||
                         o3.op == IR_MOVZX_RM8 || o3.op == IR_MOVSX_RM8) &&
                        (o3.r2 & 15u) == tmp && (int32_t)(int64_t)o3.imm == 0 &&
                        !next_reads_flags(i + 4u)) {
                        uint8_t dst3 = o3.r1 & 15u;
                        uint8_t xd3 = x64_to_a64_reg(dst3);
                        int64_t delta64 = (o1.op == IR_SUB_RI64) ? -(int64_t)(int32_t)o1.imm : (int64_t)(int32_t)o1.imm;
                        if (xd3 != A64_SP && (int64_t)o1.imm == (int64_t)(int32_t)o1.imm &&
                            delta64 >= -0x7FFF0000LL && delta64 <= 0x7FFF0000LL &&
                            (dst3 == tmp || a64_reg_dead_next(i + 4u, n, ops, tmp))) {
                            int32_t delta = (int32_t)delta64;
                            if (delta >= -256 && delta <= 255 && xd3 != xe) {
                                if      (o3.op == IR_MOV_RM64)   a.ldr64_pre(xd3, xe, delta);
                                else if (o3.op == IR_MOV_RM32)   a.ldr32_pre(xd3, xe, delta);
                                else if (o3.op == IR_MOVSXD_RM)  a.ldrsw_pre(xd3, xe, delta);
                                else if (o3.op == IR_MOVZX_RM16) a.ldrh_pre(xd3, xe, delta);
                                else if (o3.op == IR_MOVSX_RM16) a.ldrsh64_pre(xd3, xe, delta);
                                else if (o3.op == IR_MOVZX_RM8)  a.ldrb_pre(xd3, xe, delta);
                                else                             a.ldrsb64_pre(xd3, xe, delta);
                                return 4u;
                            } else {
                                a.add_any_imm(true, xe, xe, delta);
                                if      (o3.op == IR_MOV_RM64)   a.ldr64(xd3, xe, 0);
                                else if (o3.op == IR_MOV_RM32)   a.ldr32(xd3, xe, 0);
                                else if (o3.op == IR_MOVSXD_RM)  a.ldrsw(xd3, xe, 0);
                                else if (o3.op == IR_MOVZX_RM16) a.ldrh(xd3, xe, 0);
                                else if (o3.op == IR_MOVSX_RM16) a.ldrsh64(xd3, xe, 0);
                                else if (o3.op == IR_MOVZX_RM8)  a.ldrb(xd3, xe, 0);
                                else                             a.ldrsb64(xd3, xe, 0);
                                return 4u;
                            }
                        }
                    }
                }
                // 1r. Wave 25 4-op: ext_load64 tmp, xe; MOV_RR64/ext_load64 saved, xe; ADD/SUB_RI64/LEA tmp, imm; ext_store64 [rbp, same_ext], tmp
                // -> 2-insn `mov xsaved, xe; add xe, xe, #imm` (eliminates redundant tmp copy in *p++ loops!)
                if (is64_val && (k == 1u || k == 11u) && i + 3u < c_e &&
                    (ops[i + 2u].flags & 0x31u) == 0u && (ops[i + 3u].flags & 0x31u) == 0u) {
                    bool o1_copy = (o1.op == IR_MOV_RR64 && (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp) ||
                                   (o1.op == IR_MOV_RM64 && (o1.r2 & 15u) == RBP &&
                                    (int32_t)(int64_t)o1.imm == (int32_t)(int64_t)o0.imm && (o1.r1 & 15u) != tmp);
                    const IrOp& o2 = ops[i + 2u];
                    const IrOp& o3 = ops[i + 3u];
                    bool o2_inc = ((o2.op == IR_ADD_RI64 || o2.op == IR_SUB_RI64) && (o2.r1 & 15u) == tmp) ||
                                  (o2.op == IR_LEA && (o2.r1 & 15u) == tmp && (o2.r2 & 15u) == tmp);
                    if (o1_copy && o2_inc && o3.op == IR_MOV_MR64 &&
                        (o3.r1 & 15u) == RBP && (o3.r2 & 15u) == tmp &&
                        (int32_t)(int64_t)o3.imm == (int32_t)(int64_t)o0.imm &&
                        !next_reads_flags(i + 4u) && a64_reg_dead_next(i + 4u, n, ops, tmp)) {
                        uint8_t xsaved = x64_to_a64_reg(o1.r1);
                        int64_t delta64 = (o2.op == IR_SUB_RI64) ? -(int64_t)(int32_t)o2.imm : (int64_t)(int32_t)o2.imm;
                        if (xsaved != A64_SP && (int64_t)o2.imm == (int64_t)(int32_t)o2.imm &&
                            delta64 >= -0x7FFF0000LL && delta64 <= 0x7FFF0000LL) {
                            a.mov_rr(true, xsaved, xe);
                            a.add_any_imm(true, xe, xe, (int32_t)delta64);
                            return 4u;
                        }
                    }
                }
                // 1r-32. Wave 48C 4-op: ext_load32 tmp, xe; MOV_RR64/32/ext_load32 saved, tmp; ADD/SUB_RI/LEA tmp, imm; ext_store32 [rbp, same_ext], tmp
                // -> 2-insn `mov wsaved, we; add/sub we, we, #imm` (32-bit post-inc/dec loops!)
                if (o0.op == IR_MOV_RM32 && (k == 3u || k == 4u || k == 12u) && i + 3u < c_e &&
                    (ops[i + 2u].flags & 0x31u) == 0u && (ops[i + 3u].flags & 0x31u) == 0u) {
                    bool o1_copy = ((o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) &&
                                    (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp) ||
                                   (o1.op == IR_MOV_RM32 && (o1.r2 & 15u) == RBP &&
                                    (int32_t)(int64_t)o1.imm == (int32_t)(int64_t)o0.imm && (o1.r1 & 15u) != tmp);
                    const IrOp& o2 = ops[i + 2u];
                    const IrOp& o3 = ops[i + 3u];
                    bool o2_inc = ((o2.op == IR_ADD_RI64 || o2.op == IR_SUB_RI64 ||
                                    o2.op == IR_ADD_RI32 || o2.op == IR_SUB_RI32) && (o2.r1 & 15u) == tmp) ||
                                  (o2.op == IR_LEA && (o2.r1 & 15u) == tmp && (o2.r2 & 15u) == tmp);
                    if (o1_copy && o2_inc && o3.op == IR_MOV_MR32 &&
                        (o3.r1 & 15u) == RBP && (o3.r2 & 15u) == tmp &&
                        (int32_t)(int64_t)o3.imm == (int32_t)(int64_t)o0.imm &&
                        !next_reads_flags(i + 4u) && a64_reg_dead_next(i + 4u, n, ops, tmp)) {
                        uint8_t xsaved = x64_to_a64_reg(o1.r1);
                        bool is_sub = (o2.op == IR_SUB_RI64 || o2.op == IR_SUB_RI32);
                        int64_t delta64 = is_sub ? -(int64_t)(int32_t)o2.imm : (int64_t)(int32_t)o2.imm;
                        if (xsaved != A64_SP && (int64_t)o2.imm == (int64_t)(int32_t)o2.imm &&
                            delta64 >= -0x7FFF0000LL && delta64 <= 0x7FFF0000LL) {
                            a.mov_rr(false, xsaved, xe);
                            a.add_any_imm(false, xe, xe, (int32_t)delta64);
                            return 4u;
                        }
                    }
                }
                // 1q. Wave 22 3-op: ext_load tmp, xe (64b); LEA/ADD_RI64 ptr, [tmp + d1]; LOAD/STORE [ptr + d2]
                // -> 1-insn `ldr*/str* [xe, d1 + d2]` (eliminates pointer arithmetic for struct field accesses!)
                if (is64_val && i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
                    bool is_ptr_off = (o1.op == IR_LEA && (o1.r2 & 15u) == tmp) ||
                                      ((o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64) && (o1.r1 & 15u) == tmp);
                    if (is_ptr_off && (int64_t)o1.imm == (int64_t)(int32_t)o1.imm) {
                        uint8_t ptr = o1.r1 & 15u;
                        int64_t d1 = (o1.op == IR_SUB_RI64) ? -(int64_t)(int32_t)o1.imm : (int64_t)(int32_t)o1.imm;
                        const IrOp& o2 = ops[i + 2u];
                        int64_t tot64 = d1 + (int64_t)(int32_t)o2.imm;
                        if (tot64 >= -256 && tot64 <= 32760 && !next_reads_flags(i + 3u)) {
                            int32_t tot = (int32_t)tot64;
                            // Load through [ptr + d2]
                            if ((o2.op == IR_MOV_RM64 || o2.op == IR_MOV_RM32 || o2.op == IR_MOVSXD_RM ||
                                 o2.op == IR_MOVZX_RM16 || o2.op == IR_MOVSX_RM16 ||
                                 o2.op == IR_MOVZX_RM8 || o2.op == IR_MOVSX_RM8) &&
                                (o2.r2 & 15u) == ptr) {
                                uint8_t dst2 = o2.r1 & 15u, xd2 = x64_to_a64_reg(dst2);
                                int sh = (o2.op == IR_MOV_RM64) ? 3 : ((o2.op == IR_MOV_RM32 || o2.op == IR_MOVSXD_RM) ? 2 : ((o2.op == IR_MOVZX_RM16 || o2.op == IR_MOVSX_RM16) ? 1 : 0));
                                uint32_t sc = 1u << sh;
                                bool fits = (tot >= -256 && tot <= 255) || (tot >= 0 && ((uint32_t)tot & (sc - 1u)) == 0u && ((uint32_t)tot >> sh) < 4096u);
                                bool ptr_dead = (dst2 == ptr) || a64_reg_dead_next(i + 3u, n, ops, ptr);
                                bool tmp_dead = (tmp == ptr) ? ptr_dead : ((dst2 == tmp) || a64_reg_dead_next(i + 3u, n, ops, tmp));
                                if (fits && xd2 != A64_SP && ptr_dead && tmp_dead) {
                                    if      (o2.op == IR_MOV_RM64)   a.ldr64(xd2, xe, tot);
                                    else if (o2.op == IR_MOV_RM32)   a.ldr32(xd2, xe, tot);
                                    else if (o2.op == IR_MOVSXD_RM)  a.ldrsw(xd2, xe, tot);
                                    else if (o2.op == IR_MOVZX_RM16) a.ldrh(xd2, xe, tot);
                                    else if (o2.op == IR_MOVSX_RM16) a.ldrsh64(xd2, xe, tot);
                                    else if (o2.op == IR_MOVZX_RM8)  a.ldrb(xd2, xe, tot);
                                    else                             a.ldrsb64(xd2, xe, tot);
                                    return 3u;
                                }
                            }
                            // Store through [ptr + d2]
                            if ((o2.op == IR_MOV_MR64 || o2.op == IR_MOV_MR32 || o2.op == IR_MOV_MR16 || o2.op == IR_MOV_MR8) &&
                                (o2.r1 & 15u) == ptr && (o2.r2 & 15u) != ptr && (o2.r2 & 15u) != tmp) {
                                uint8_t xv2 = x64_to_a64_reg(o2.r2);
                                int sh = (o2.op == IR_MOV_MR64) ? 3 : ((o2.op == IR_MOV_MR32) ? 2 : ((o2.op == IR_MOV_MR16) ? 1 : 0));
                                uint32_t sc = 1u << sh;
                                bool fits = (tot >= -256 && tot <= 255) || (tot >= 0 && ((uint32_t)tot & (sc - 1u)) == 0u && ((uint32_t)tot >> sh) < 4096u);
                                bool ptr_dead = a64_reg_dead_next(i + 3u, n, ops, ptr);
                                bool tmp_dead = (tmp == ptr) ? ptr_dead : a64_reg_dead_next(i + 3u, n, ops, tmp);
                                if (fits && xv2 != A64_SP && ptr_dead && tmp_dead) {
                                    if      (o2.op == IR_MOV_MR64) a.str64(xv2, xe, tot);
                                    else if (o2.op == IR_MOV_MR32) a.str32(xv2, xe, tot);
                                    else if (o2.op == IR_MOV_MR16) a.strh(xv2, xe, tot);
                                    else                           a.strb(xv2, xe, tot);
                                    return 3u;
                                }
                            }
                        }
                        // Wave 42 4-op: ext_load64 tmp, xe; LEA/ADD/SUB ptr, [tmp+d1]; MOV_RI val, imm; MOV_MR [ptr+d2], val
                        // -> 1-insn `str xzr/wzr, [xe, d1+d2]` (if imm==0 & val dead) or `mov val, #imm; str val, [xe, d1+d2]`
                        if (i + 3u < c_e && (ops[i + 3u].flags & 0x31u) == 0u &&
                            (o2.op == IR_MOV_RI32 || o2.op == IR_MOV_RI64) && (o2.r1 & 15u) != ptr) {
                            uint8_t val_r = o2.r1 & 15u;
                            const IrOp& o3 = ops[i + 3u];
                            if ((o3.op == IR_MOV_MR64 || o3.op == IR_MOV_MR32 || o3.op == IR_MOV_MR16 || o3.op == IR_MOV_MR8) &&
                                (o3.r1 & 15u) == ptr && (o3.r2 & 15u) == val_r && !next_reads_flags(i + 4u)) {
                                int64_t tot4 = d1 + (int64_t)(int32_t)o3.imm;
                                int sh = (o3.op == IR_MOV_MR64) ? 3 : ((o3.op == IR_MOV_MR32) ? 2 : ((o3.op == IR_MOV_MR16) ? 1 : 0));
                                uint32_t sc = 1u << sh;
                                bool fits = (tot4 >= -256 && tot4 <= 255) ||
                                            (tot4 >= 0 && tot4 <= 32760 && ((uint32_t)tot4 & (sc - 1u)) == 0u && ((uint32_t)tot4 >> sh) < 4096u);
                                bool ptr_dead = a64_reg_dead_next(i + 4u, n, ops, ptr);
                                bool tmp_dead = (tmp == ptr) ? ptr_dead : ((tmp == val_r) ? true : a64_reg_dead_next(i + 4u, n, ops, tmp));
                                uint8_t xv = x64_to_a64_reg(val_r);
                                if (fits && xv != A64_SP && ptr_dead && tmp_dead) {
                                    int32_t tot = (int32_t)tot4;
                                    if (o2.imm == 0ULL && a64_reg_dead_next(i + 4u, n, ops, val_r)) {
                                        if      (o3.op == IR_MOV_MR64) a.str64(A64_ZR, xe, tot);
                                        else if (o3.op == IR_MOV_MR32) a.str32(A64_ZR, xe, tot);
                                        else if (o3.op == IR_MOV_MR16) a.strh(A64_ZR, xe, tot);
                                        else                           a.strb(A64_ZR, xe, tot);
                                        return 4u;
                                    } else {
                                        if (o2.op == IR_MOV_RI64) a.mov_imm64(xv, o2.imm);
                                        else                      a.mov_imm32(xv, (uint32_t)o2.imm);
                                        if      (o3.op == IR_MOV_MR64) a.str64(xv, xe, tot);
                                        else if (o3.op == IR_MOV_MR32) a.str32(xv, xe, tot);
                                        else if (o3.op == IR_MOV_MR16) a.strh(xv, xe, tot);
                                        else                           a.strb(xv, xe, tot);
                                        return 4u;
                                    }
                                }
                            }
                        }
                    }
                }
                // 1n. Wave 12A/32 2-op/3-op: ext_load tmp, xe (64b); IR_LEA dst, [tmp + d1] [; ADD/SUB/LEA dst, d2]
                if (is64_val && o1.op == IR_LEA && (o1.r2 & 15u) == tmp) {
                    uint8_t dst = o1.r1 & 15u, xd = x64_to_a64_reg(dst);
                    int64_t d1 = (int64_t)(int32_t)(int64_t)o1.imm;
                    if (xd != A64_SP && i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
                        const IrOp& o2 = ops[i + 2u];
                        bool is_add_same = (o2.op == IR_ADD_RI64 || o2.op == IR_SUB_RI64) && (o2.r1 & 15u) == dst;
                        bool is_lea_chain = (o2.op == IR_LEA && (o2.r2 & 15u) == dst);
                        if ((is_add_same || is_lea_chain) && !next_reads_flags(i + 3u)) {
                            uint8_t dst2 = o2.r1 & 15u, xd2 = x64_to_a64_reg(dst2);
                            if (xd2 != A64_SP &&
                                (dst2 == dst || a64_reg_dead_next(i + 3u, n, ops, dst)) &&
                                (dst2 == tmp || dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                                int64_t d2 = (int64_t)(int32_t)(int64_t)o2.imm;
                                if (o2.op == IR_SUB_RI64) d2 = -d2;
                                int64_t tot = d1 + d2;
                                if (tot >= -2147483647LL && tot <= 2147483647LL) {
                                    a.add_any_imm(true, xd2, xe, (int32_t)tot);
                                    return 3u;
                                }
                            }
                        }
                    }
                    if (xd != A64_SP && i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
                        const IrOp& o2 = ops[i + 2u];
                        if (o2.op == IR_MOV_RR64 && (o2.r2 & 15u) == dst) {
                            uint8_t dst2 = o2.r1 & 15u, xd2 = x64_to_a64_reg(dst2);
                            if (xd2 != A64_SP &&
                                (dst2 == dst || a64_reg_dead_next(i + 3u, n, ops, dst)) &&
                                (dst2 == tmp || dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                                a.add_any_imm(true, xd2, xe, (int32_t)d1);
                                return 3u;
                            }
                        }
                        if (o2.op == IR_MOV_MR64 && (o2.r1 & 15u) == RBP && (o2.r2 & 15u) == dst &&
                            (int32_t)(int64_t)o2.imm < 0 &&
                            a64_reg_dead_next(i + 3u, n, ops, dst) &&
                            (dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                            int ei2 = ext->find((int32_t)(int64_t)o2.imm);
                            if (ei2 >= 0) {
                                a.add_any_imm(true, ext->a64_reg[ei2], xe, (int32_t)d1);
                                return 3u;
                            }
                        }
                    }
                    if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp))) {
                        a.add_any_imm(true, xd, xe, (int32_t)d1);
                        return 2u;
                    }
                }
                // 1i. Wave 10C/12A/38 3-op: ext_load tmp, xe1; ALU tmp, ...; ext_store [rbp, ext2], tmp -> 1-insn ALU xe2, xe1, ...
                if (i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
                    const IrOp& o2 = ops[i + 2u];
                    // Wave 38: MOVSXD_RM tmp, xe1 (32-bit); ADD/SUB_RI64/LEA tmp, imm; ext_store32 [rbp, ext2], tmp -> add w_ext2, w_ext1, #imm
                    bool o1_inc64 = ((o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64) && (o1.r1 & 15u) == tmp) ||
                                    (o1.op == IR_LEA && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) == tmp);
                    if (is32_val && o0.op == IR_MOVSXD_RM && o1_inc64 &&
                        o2.op == IR_MOV_MR32 && (o2.r1 & 15u) == RBP && (o2.r2 & 15u) == tmp &&
                        (int32_t)(int64_t)o2.imm < 0 && !next_reads_flags(i + 3u) &&
                        a64_reg_dead_next(i + 3u, n, ops, tmp)) {
                        int32_t imm = (int32_t)(int64_t)o1.imm;
                        if (imm != (-2147483647 - 1)) {
                            if (o1.op == IR_SUB_RI64) imm = -imm;
                            int ei2 = ext->find((int32_t)(int64_t)o2.imm);
                            if (ei2 >= 0) {
                                uint8_t k2 = ext->kind[ei2];
                                if (k2 == 3u || k2 == 4u || k2 == 12u) {
                                    a.add_any_imm(false, ext->a64_reg[ei2], xe, imm);
                                    return 3u;
                                } else if (k2 == 11u) {
                                    a.add_any_imm(false, A64_IP0, xe, imm);
                                    a.bfi64_low32(ext->a64_reg[ei2], A64_IP0);
                                    return 3u;
                                }
                            }
                        }
                    }
                    bool alu64 = false, alu_r2 = false, alu_cl = false;
                    if (a64_is_alu3_op(o1.op, alu64, alu_r2, alu_cl) && (o1.r1 & 15u) == tmp &&
                        (!alu64 || is64_val) &&
                        (o2.r1 & 15u) == RBP && (o2.r2 & 15u) == tmp && (int32_t)(int64_t)o2.imm < 0 &&
                        !next_reads_flags(i + 3u) &&
                        a64_reg_dead_next(i + 3u, n, ops, tmp)) {
                        int ei2 = ext->find((int32_t)(int64_t)o2.imm);
                        if (ei2 >= 0) {
                            uint8_t k2 = ext->kind[ei2];
                            bool match2 = (alu64 && o2.op == IR_MOV_MR64) ||
                                          (!alu64 && o2.op == IR_MOV_MR32 && (k2 == 3u || k2 == 4u || k2 == 12u));
                            if (match2) {
                                uint8_t xm = 0u;
                                if (alu_r2) xm = ((o1.r2 & 15u) == tmp) ? xe : x64_to_a64_reg(o1.r2);
                                else if (alu_cl) xm = (RCX == tmp) ? xe : x64_to_a64_reg(RCX);
                                if ((!alu_r2 && !alu_cl) || xm != A64_SP) {
                                    a64_emit_alu3(o1, ext->a64_reg[ei2], xe, xm, a);
                                    return 3u;
                                }
                            } else if (!alu64 && o2.op == IR_MOV_MR32 && k2 == 11u) {
                                uint8_t xm = 0u;
                                if (alu_r2) xm = ((o1.r2 & 15u) == tmp) ? xe : x64_to_a64_reg(o1.r2);
                                else if (alu_cl) xm = (RCX == tmp) ? xe : x64_to_a64_reg(RCX);
                                if ((!alu_r2 && !alu_cl) || xm != A64_SP) {
                                    a64_emit_alu3(o1, A64_IP0, xe, xm, a);
                                    a.bfi64_low32(ext->a64_reg[ei2], A64_IP0);
                                    return 3u;
                                }
                            }
                        }
                    } else if (is32_val &&
                               ((o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64) ||
                                (o1.op == IR_LEA && (o1.r2 & 15u) == tmp)) &&
                               (o1.r1 & 15u) == tmp && o2.op == IR_MOV_MR32 &&
                               (o2.r1 & 15u) == RBP && (o2.r2 & 15u) == tmp && (int32_t)(int64_t)o2.imm < 0 &&
                               !next_reads_flags(i + 3u) &&
                               a64_reg_dead_next(i + 3u, n, ops, tmp)) {
                        int32_t imm = (int32_t)(int64_t)o1.imm;
                        if (imm != (-2147483647 - 1)) {
                            if (o1.op == IR_SUB_RI64) imm = -imm;
                            int ei2 = ext->find((int32_t)(int64_t)o2.imm);
                            if (ei2 >= 0) {
                                uint8_t k2 = ext->kind[ei2];
                                if (k2 == 3u || k2 == 4u || k2 == 12u) {
                                    a.add_any_imm(false, ext->a64_reg[ei2], xe, imm);
                                    return 3u;
                                } else if (k2 == 11u) {
                                    a.add_any_imm(false, A64_IP0, xe, imm);
                                    a.bfi64_low32(ext->a64_reg[ei2], A64_IP0);
                                    return 3u;
                                }
                            }
                        }
                    }
                }
                // 1j. Wave 10D 2-op/3-op: ext_load tmp, xe; ALU tmp, [src2/imm] [; MOV_RR dst, tmp] -> 1-insn 3-addr ALU xdst, xe, ...
                {
                    bool alu64 = false, alu_r2 = false, alu_cl = false;
                    if (a64_is_alu3_op(o1.op, alu64, alu_r2, alu_cl) && (o1.r1 & 15u) == tmp &&
                        (!alu64 || is64_val)) {
                        uint8_t xm = 0u;
                        if (alu_r2) xm = ((o1.r2 & 15u) == tmp) ? xe : x64_to_a64_reg(o1.r2);
                        else if (alu_cl) xm = (RCX == tmp) ? xe : x64_to_a64_reg(RCX);
                        if ((!alu_r2 && !alu_cl) || xm != A64_SP) {
                            if (i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
                                const IrOp& o2 = ops[i + 2u];
                                bool mov_ok = (o2.op == IR_MOV_RR64) || (!alu64 && o2.op == IR_MOV_RR32);
                                if (mov_ok && (o2.r2 & 15u) == tmp && !next_reads_flags(i + 3u)) {
                                    uint8_t dst = o2.r1 & 15u;
                                    uint8_t xd = x64_to_a64_reg(dst);
                                    if (xd != A64_SP && (dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                                        a64_emit_alu3(o1, xd, xe, xm, a);
                                        return 3u;
                                    }
                                }
                            }
                            uint8_t xd = x64_to_a64_reg(tmp);
                            if (xd != A64_SP && !next_reads_flags(i + 2u)) {
                                a64_emit_alu3(o1, xd, xe, xm, a);
                                return 2u;
                            }
                        }
                    }
                }
                // 1g. Wave 9D 3-op: MOVSXD_RM tmp, [rbp, ext]; ADD_RR64 tmp, base; LOAD dst, [tmp, 0] -> ldr* [x_base, w_ext, sxtw]
                if (o0.op == IR_MOVSXD_RM && (k == 2u || k == 11u || k == 12u) &&
                    i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u &&
                    o1.op == IR_ADD_RR64 && (o1.r1 & 15u) == tmp && (o1.r2 & 15u) != tmp &&
                    !next_reads_flags(i + 2u)) {
                    const IrOp& o2 = ops[i + 2u];
                    if ((o2.op == IR_MOVZX_RM8 || o2.op == IR_MOVZX_RM16 || o2.op == IR_MOV_RM32 ||
                         o2.op == IR_MOV_RM64 || o2.op == IR_MOVSXD_RM) &&
                        (o2.r2 & 15u) == tmp && o2.imm == 0ULL) {
                        uint8_t dst = o2.r1 & 15u, xd = x64_to_a64_reg(dst);
                        uint8_t xbase = x64_to_a64_reg(o1.r2);
                        if (xd != A64_SP && xbase != A64_SP &&
                            (dst == tmp || a64_reg_dead_next(i + 3u, n, ops, tmp))) {
                            if      (o2.op == IR_MOVZX_RM8)  a.ldrb_reg_sxtw(xd, xbase, xe);
                            else if (o2.op == IR_MOVZX_RM16) a.ldrh_reg_sxtw(xd, xbase, xe);
                            else if (o2.op == IR_MOV_RM32)   a.ldr32_reg_sxtw(xd, xbase, xe);
                            else if (o2.op == IR_MOV_RM64)   a.ldr64_reg_sxtw(xd, xbase, xe);
                            else                             a.ldrsw_reg_sxtw(xd, xbase, xe);
                            return 3u;
                        }
                    }
                }
            } else if (o0.op == IR_MOVZX_RM8 || o0.op == IR_MOVZX_RM16 ||
                       o0.op == IR_MOVSX_RM8 || o0.op == IR_MOVSX_RM16) {
                // 1b-ext (Wave 23): Non-clean byte/halfword ext_load + CMP_RR32 other, tmp -> 1-insn CMP Wother, Wxe, <ext>!
                uint8_t tmp = o0.r1 & 15u;
                uint8_t xe = ext->a64_reg[ei];
                if (o1.op == IR_CMP_RR32 && (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp &&
                    a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                    uint8_t xr1 = x64_to_a64_reg(o1.r1);
                    if (xr1 != A64_SP) {
                        uint8_t opt = (o0.op == IR_MOVZX_RM8) ? 0u : (o0.op == IR_MOVZX_RM16 ? 1u : (o0.op == IR_MOVSX_RM8 ? 4u : 5u));
                        a.subs_ext32(A64_ZR, xr1, xe, opt);
                        return 2u;
                    }
                }
                // 1l-narrow (Wave 30): Non-clean byte/halfword ext_load + narrow store -> direct strb/strh xe, [base, #disp]
                bool narrow_ok = ((o0.op == IR_MOVZX_RM8 || o0.op == IR_MOVSX_RM8) && o1.op == IR_MOV_MR8) ||
                                 ((o0.op == IR_MOVZX_RM16 || o0.op == IR_MOVSX_RM16) && o1.op == IR_MOV_MR16);
                if (narrow_ok && (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp &&
                    a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                    uint8_t base = o1.r1 & 15u, xb = x64_to_a64_reg(base);
                    int32_t d1 = (int32_t)(int64_t)o1.imm;
                    bool is_ext_dst = (xb == A64_FP && d1 < 0 && ext->find(d1) >= 0);
                    if (!is_ext_dst) {
                        uint8_t mb; int32_t mo; fix_fp_base(xb, d1, mb, mo);
                        if (o1.op == IR_MOV_MR8) a.strb(xe, mb, mo);
                        else                     a.strh(xe, mb, mo);
                        return 2u;
                    }
                }
            }
        }
    }

    // Case 2e (Wave 12A 3-op): MOV_RR64/32 tmp, src1; ALU tmp, [src2/imm]; ext_store [RBP, ext], tmp -> 1-insn ALU xe, xsrc1, ...
    if ((o0.op == IR_MOV_RR64 || o0.op == IR_MOV_RR32) && i + 2u < c_e && (ops[i + 2u].flags & 0x31u) == 0u) {
        const IrOp& o2 = ops[i + 2u];
        uint8_t tmp = o0.r1 & 15u, src1 = o0.r2 & 15u;
        bool alu64 = false, alu_r2 = false, alu_cl = false;
        if (a64_is_alu3_op(o1.op, alu64, alu_r2, alu_cl) && (o1.r1 & 15u) == tmp &&
            (!alu64 || o0.op == IR_MOV_RR64) &&
            (o2.op == IR_MOV_MR64 || o2.op == IR_MOV_MR32) &&
            (o2.r1 & 15u) == RBP && (o2.r2 & 15u) == tmp && (int32_t)(int64_t)o2.imm < 0 &&
            !next_reads_flags(i + 3u) && a64_reg_dead_next(i + 3u, n, ops, tmp)) {
            int ei = ext->find((int32_t)(int64_t)o2.imm);
            if (ei >= 0) {
                uint8_t k = ext->kind[ei];
                bool match = (alu64 && o2.op == IR_MOV_MR64) ||
                             (!alu64 && o2.op == IR_MOV_MR32 && (k == 3u || k == 4u || k == 12u));
                if (match) {
                    uint8_t xn = x64_to_a64_reg(src1);
                    uint8_t xm = 0u;
                    if (alu_r2) xm = ((o1.r2 & 15u) == tmp) ? xn : x64_to_a64_reg(o1.r2);
                    else if (alu_cl) xm = (RCX == tmp) ? xn : x64_to_a64_reg(RCX);
                    if (xn != A64_SP && ((!alu_r2 && !alu_cl) || xm != A64_SP)) {
                        a64_emit_alu3(o1, ext->a64_reg[ei], xn, xm, a);
                        return 3u;
                    }
                }
            }
        }
    }

    // Case 2: Reverse store fusion: ALU/LEA/EXTEND/MOV/LOAD tmp, ...; MOV_MR64/32 [RBP, -ext_disp], tmp -> direct into xe!
    if ((o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32) && (o1.r1 & 15u) == RBP && (int32_t)(int64_t)o1.imm < 0) {
        int ei = ext->find((int32_t)(int64_t)o1.imm);
        if (ei >= 0) {
            bool is64 = false, uses_r2 = false, uses_cl = false;
            uint8_t k = ext->kind[ei];
            uint8_t xe = ext->a64_reg[ei];
            if (a64_is_alu3_op(o0.op, is64, uses_r2, uses_cl)) {
                uint8_t tmp = o0.r1 & 15u;
                bool shl32_ok = (o0.op == IR_SHL_I64 && o0.r2 >= 1u && o0.r2 <= 31u &&
                                 o1.op == IR_MOV_MR32 && (k == 3u || k == 4u || k == 12u));
                bool match = (is64 && o1.op == IR_MOV_MR64) ||
                             (!is64 && o1.op == IR_MOV_MR32 && (k == 3u || k == 4u || k == 12u)) ||
                             shl32_ok;
                if (match && (o1.r2 & 15u) == tmp && !next_reads_flags(i + 2u) &&
                    a64_reg_dead_next(i + 2u, n, ops, tmp)) {
                    uint8_t xn = x64_to_a64_reg(tmp);
                    uint8_t xm = uses_r2 ? x64_to_a64_reg(o0.r2 & 15u) : (uses_cl ? x64_to_a64_reg(RCX) : 0u);
                    if (xn != A64_SP && ((!uses_r2 && !uses_cl) || xm != A64_SP)) {
                        if (shl32_ok) a.lsl_imm32(xe, xn, o0.r2);
                        else          a64_emit_alu3(o0, xe, xn, xm, a);
                        return 2u;
                    }
                }
            }
            // 2c. Wave 12A: IR_LEA tmp, [base + disp]; ext_store [RBP, ext], tmp -> add_any_imm xe, xbase, disp
            if (o0.op == IR_LEA && o1.op == IR_MOV_MR64 && (o1.r2 & 15u) == (o0.r1 & 15u) &&
                a64_reg_dead_next(i + 2u, n, ops, o0.r1 & 15u)) {
                uint8_t xb = x64_to_a64_reg(o0.r2);
                if (xb != A64_SP) {
                    a.add_any_imm(true, xe, xb, (int32_t)(int64_t)o0.imm);
                    return 2u;
                }
            }
            // 2d. Wave 12A/35: MOVSXD/SX/ZX tmp, src; ext_store [RBP, ext], tmp -> extend directly into xe!
            if ((o0.op == IR_MOVSXD_RR || o0.op == IR_MOVSX_RR8 || o0.op == IR_MOVZX_RR8 ||
                 o0.op == IR_MOVSX_RR16 || o0.op == IR_MOVZX_RR16) &&
                (o1.op == IR_MOV_MR64 ||
                 (o1.op == IR_MOV_MR32 && (k == 3u || k == 4u || k == 12u) &&
                  (o0.op == IR_MOVSXD_RR || o0.op == IR_MOVZX_RR8 || o0.op == IR_MOVZX_RR16))) &&
                (o1.r2 & 15u) == (o0.r1 & 15u) &&
                a64_reg_dead_next(i + 2u, n, ops, o0.r1 & 15u)) {
                uint8_t xs = x64_to_a64_reg(o0.r2);
                if (xs != A64_SP) {
                    if      (o0.op == IR_MOVSXD_RR)  { if (o1.op == IR_MOV_MR32) a.mov_rr(false, xe, xs); else a.sxtw64(xe, xs); }
                    else if (o0.op == IR_MOVSX_RR8)  a.sxtb64(xe, xs);
                    else if (o0.op == IR_MOVZX_RR8)  a.uxtb32(xe, xs);
                    else if (o0.op == IR_MOVSX_RR16) a.sxth64(xe, xs);
                    else                             a.uxth32(xe, xs);
                    return 2u;
                }
            }
            // 2b. Wave 10C/11C/18: MOV_RI/MOV_RR/LOAD (incl. non-ext [RBP] stack & sub-word) tmp; ext_store [RBP, ext], tmp -> direct into xe!
            if ((o0.op == IR_MOV_RI64 || o0.op == IR_MOV_RI32 ||
                 o0.op == IR_MOV_RR64 || o0.op == IR_MOV_RR32 ||
                 o0.op == IR_MOV_RM64 || o0.op == IR_MOV_RM32 ||
                 o0.op == IR_MOVSXD_RM || o0.op == IR_MOVZX_RM8 || o0.op == IR_MOVZX_RM16 ||
                 o0.op == IR_MOVSX_RM8 || o0.op == IR_MOVSX_RM16) &&
                (o1.r2 & 15u) == (o0.r1 & 15u) &&
                a64_reg_dead_next(i + 2u, n, ops, o0.r1 & 15u)) {
                bool m64 = (o1.op == IR_MOV_MR64);
                bool m32 = (o1.op == IR_MOV_MR32 && (k == 3u || k == 4u || k == 12u));
                if (o0.op == IR_MOV_RI64 && m64) { a.mov_imm64(xe, o0.imm); return 2u; }
                if (o0.op == IR_MOV_RI32 && (m32 || m64)) { a.mov_imm32(xe, (uint32_t)o0.imm); return 2u; }
                if ((o0.op == IR_MOV_RR64 && (m64 || m32)) || (o0.op == IR_MOV_RR32 && (m32 || m64))) {
                    uint8_t xs = x64_to_a64_reg(o0.r2);
                    if (xs != A64_SP) { a.mov_rr(o0.op == IR_MOV_RR64 && m64, xe, xs); return 2u; }
                }
                if ((o0.op == IR_MOV_RR32 || o0.op == IR_MOV_RR64) && o1.op == IR_MOV_MR32 && k == 2u) {
                    uint8_t xs = x64_to_a64_reg(o0.r2);
                    if (xs != A64_SP) { a.sxtw64(xe, xs); return 2u; }
                }
                if ((o0.op == IR_MOV_RM64 || o0.op == IR_MOV_RM32 || o0.op == IR_MOVSXD_RM ||
                     o0.op == IR_MOVZX_RM8 || o0.op == IR_MOVZX_RM16 ||
                     o0.op == IR_MOVSX_RM8 || o0.op == IR_MOVSX_RM16) &&
                    (o0.r2 & 15u) != RSP) {
                    int32_t d0 = (int32_t)(int64_t)o0.imm;
                    bool is_rbp = ((o0.r2 & 15u) == RBP);
                    bool is_ext_src = is_rbp && d0 < 0 && ext->find(d0) >= 0;
                    bool is_rbp_arg = is_rbp && d0 >= 16;
                    if (is_rbp_arg && o0.op == IR_MOV_RM64 && m64) {
                        if      (d0 == 16) a.mov_rr(true, xe, 6);
                        else if (d0 == 24) a.mov_rr(true, xe, 7);
                        else               a.ldr64(xe, A64_FP, d0 - 16);
                        return 2u;
                    }
                    if (!is_ext_src && !is_rbp_arg) {
                        uint8_t xb = x64_to_a64_reg(o0.r2);
                        if (xb != A64_SP) {
                            uint8_t mb; int32_t mo; fix_fp_base(xb, d0, mb, mo);
                            if (o0.op == IR_MOV_RM64 && m64)                    { a.ldr64(xe, mb, mo);   return 2u; }
                            if (o0.op == IR_MOV_RM32 && (m32 || m64))           { a.ldr32(xe, mb, mo);   return 2u; }
                            if (o0.op == IR_MOVSXD_RM && m64)                   { a.ldrsw(xe, mb, mo);   return 2u; }
                            if (o0.op == IR_MOVZX_RM8 && (m32 || m64))          { a.ldrb(xe, mb, mo);    return 2u; }
                            if (o0.op == IR_MOVZX_RM16 && (m32 || m64))         { a.ldrh(xe, mb, mo);    return 2u; }
                            if (o0.op == IR_MOVSX_RM8 && m64)                   { a.ldrsb64(xe, mb, mo); return 2u; }
                            if (o0.op == IR_MOVSX_RM16 && m64)                  { a.ldrsh64(xe, mb, mo); return 2u; }
                        }
                    }
                }
            }
        }
    }
    return 0u;
}


// Wave 21: Deferred Ext-Load Elision across 1..8 intervening independent instructions.
// Eliminates `mov xtmp, xext; <independent ops>; <single consumer of tmp where tmp dies>`
// by eliding the mov and substituting `xext` directly at `use_idx`.
// Wave 22/30: Multi-use deferred ext-reg load forwarding (up to 15 ops ahead).
// Elides `mov tmp, xext` and substitutes `xext` across all consumers until `tmp` dies or is overwritten.
struct A64DeferredExt {
    uint8_t  tmp;       // 0..15, or 0xFF when inactive
    uint8_t  xe;        // AArch64 hardware register of ext slot
    uint8_t  is64_val;  // 1 if full 64-bit value is valid in xe
    uint32_t start_idx; // IR index of the deferred ext_load
    uint32_t last_idx;  // final consumer IR index
    uint16_t use_mask;  // bit (j - start_idx) set for each consumer j in (start_idx .. last_idx]

    __device__ __forceinline__ uint32_t next_use(uint32_t cur, uint32_t c_e) const {
        if (tmp == 0xFFu) return c_e;
        uint32_t rel = (cur > start_idx) ? (cur - start_idx) : 1u;
        if (rel >= 16u) return c_e;
        uint32_t m = (uint32_t)use_mask >> rel;
        if (m == 0u) return c_e;
        uint32_t idx = start_idx + rel + (uint32_t)(__ffs((int)m) - 1);
        return (idx < c_e) ? idx : c_e;
    }
};

__device__ __forceinline__ bool a64_op_safe_skip_for_ext(const IrOp& o, uint8_t tmp, int32_t off) {
    uint8_t r1 = o.r1 & 15u, r2 = o.r2 & 15u;
    switch (o.op) {
        case IR_NOP:
            return true;
        case IR_MOV_RI64: case IR_MOV_RI32: case IR_LEA_RIP_RELOC:
        case IR_MOV_RIP_GOT: case IR_MOV_SYM_32S:
        case IR_MOVQ_RX: case IR_MOVD_RX: case IR_CVTTSD2SI64: case IR_CVTTSS2SI64:
        case IR_VHADD_I32:
            return (r1 != tmp);
        case IR_SETCC:
            return (r2 != tmp);
        case IR_MOV_RR64: case IR_MOV_RR32: case IR_LEA:
        case IR_MOV_RM64: case IR_MOV_RM32: case IR_MOVSXD_RM:
        case IR_MOVZX_RM16: case IR_MOVSX_RM16:
        case IR_MOVZX_RM8: case IR_MOVSX_RM8:
        case IR_MOVSX_RR8: case IR_MOVZX_RR8:
        case IR_MOVSX_RR16: case IR_MOVZX_RR16: case IR_MOVSXD_RR:
        case IR_IMUL_RRI64:
        case IR_BSR32: case IR_BSR64: case IR_BSF32: case IR_BSF64:
        case IR_POPCNT32: case IR_POPCNT64:
            return (r1 != tmp && r2 != tmp);
        case IR_MOV_MR64: case IR_MOV_MR32: case IR_MOV_MR16: case IR_MOV_MR8:
            if (r1 == tmp || r2 == tmp) return false;
            if (r1 == RBP && (int32_t)(int64_t)o.imm == off) return false;
            return true;
        case IR_ADD_RR64: case IR_SUB_RR64: case IR_AND_RR64: case IR_OR_RR64:
        case IR_XOR_RR64: case IR_IMUL_RR64:
        case IR_ADD_RR32: case IR_SUB_RR32: case IR_AND_RR32: case IR_OR_RR32:
        case IR_XOR_RR32: case IR_IMUL_RR32:
        case IR_CMP_RR64: case IR_CMP_RR32: case IR_TEST_RR64: case IR_TEST_RR32:
            return (r1 != tmp && r2 != tmp);
        case IR_ADD_RI64: case IR_SUB_RI64: case IR_AND_RI64: case IR_OR_RI64: case IR_XOR_RI64:
        case IR_ADD_RI32: case IR_SUB_RI32: case IR_AND_RI32: case IR_OR_RI32: case IR_XOR_RI32:
        case IR_CMP_RI64: case IR_CMP_RI32:
        case IR_SHL_I64: case IR_SHR_I64: case IR_SAR_I64:
        case IR_NEG64: case IR_NOT64: case IR_NEG32: case IR_NOT32:
        case IR_BSWAP32: case IR_BSWAP64:
            return (r1 != tmp && r1 != RSP);
        case IR_SHL_CL64: case IR_SHR_CL64: case IR_SAR_CL64:
        case IR_SHL_CL32: case IR_SHR_CL32: case IR_SAR_CL32:
            return (r1 != tmp && tmp != RCX);
        case IR_MOVSD_XM: case IR_MOVSS_XM:
        case IR_MOVQ_XR: case IR_MOVD_XR: case IR_CVTSI2SD64: case IR_CVTSI2SS64:
            return (r2 != tmp);
        case IR_MOVSD_MX: case IR_MOVSS_MX:
            return (r1 != tmp);
        default:
            return false;
    }
}

// Wave 48A: Fuse `SHL/SHR/SAR_I64 tmp, sh; ALU_RR r1, r2 [; ext_store / MOV_RR / MOVSXD_RR]`
// when the other ALU operand is a pending deferred ext-load (`def_ext.last_idx == i + 1u`)!
__device__ __noinline__ uint32_t a64_try_emit_def_ext_shift_alu(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* __restrict__ ops, Arm64Asm& a,
    const A64ExtRegs* ext, uint8_t d_tmp, uint8_t d_xe, bool d_is64)
{
    if (i + 1u >= c_e) return 0u;
    const IrOp& o0 = ops[i];
    if ((o0.op != IR_SHL_I64 && o0.op != IR_SHR_I64 && o0.op != IR_SAR_I64) || (o0.flags & 0x30u) != 0u) return 0u;
    uint8_t tmp = o0.r1 & 15u, sh = o0.r2;
    if (tmp == d_tmp) return 0u;
    const IrOp& o1 = ops[i + 1u];
    if ((o1.flags & 0x31u) != 0u) return 0u;
    bool op64 = (o1.op == IR_ADD_RR64 || o1.op == IR_SUB_RR64 || o1.op == IR_AND_RR64 ||
                 o1.op == IR_OR_RR64  || o1.op == IR_XOR_RR64);
    bool op32 = (o1.op == IR_ADD_RR32 || o1.op == IR_SUB_RR32 || o1.op == IR_AND_RR32 ||
                 o1.op == IR_OR_RR32  || o1.op == IR_XOR_RR32);
    bool sh_ok = (op64 && d_is64 && sh >= 1u && sh <= 63u) ||
                 (op32 && o0.op == IR_SHL_I64 && sh >= 1u && sh <= 31u);
    if (!sh_ok) return 0u;
    uint8_t r1 = o1.r1 & 15u, r2 = o1.r2 & 15u;
    bool is_sub = (o1.op == IR_SUB_RR64 || o1.op == IR_SUB_RR32);
    bool pair_ok = (r1 == d_tmp && r2 == tmp) || (!is_sub && r1 == tmp && r2 == d_tmp);
    uint8_t xm = x64_to_a64_reg(tmp);
    if (!pair_ok || xm == A64_SP) return 0u;
    uint8_t sht = (o0.op == IR_SHL_I64) ? 0u : ((o0.op == IR_SHR_I64) ? 1u : 2u);
    auto next_reads_flags = [&](uint32_t after_idx) -> bool {
        while (after_idx < n && ops[after_idx].op == IR_NOP) after_idx++;
        if (after_idx >= n) return false;
        uint8_t nop = ops[after_idx].op;
        return (nop == IR_JCC || nop == IR_SETCC);
    };
    auto emit_sh = [&](uint8_t xd) {
        if      (o1.op == IR_ADD_RR64 || o1.op == IR_ADD_RR32) a.add_rr_sh(op64, xd, d_xe, xm, sht, sh);
        else if (o1.op == IR_SUB_RR64 || o1.op == IR_SUB_RR32) a.sub_rr_sh(op64, xd, d_xe, xm, sht, sh);
        else if (o1.op == IR_AND_RR64 || o1.op == IR_AND_RR32) a.and_rr_sh(op64, xd, d_xe, xm, sht, sh);
        else if (o1.op == IR_OR_RR64  || o1.op == IR_OR_RR32)  a.orr_rr_sh(op64, xd, d_xe, xm, sht, sh);
        else                                                    a.eor_rr_sh(op64, xd, d_xe, xm, sht, sh);
    };
    // Optional 3rd op: ext_store [RBP, -ext2], r1 or MOV_RR / MOVSXD_RR dst, r1
    if (i + 2u < c_e && !next_reads_flags(i + 3u)) {
        const IrOp& o2 = ops[i + 2u];
        if (ext && (o2.flags & 0x31u) == 0u &&
            (o2.op == IR_MOV_MR64 || o2.op == IR_MOV_MR32) &&
            (o2.r1 & 15u) == RBP && (int32_t)(int64_t)o2.imm < 0 && (o2.r2 & 15u) == r1) {
            int ei2 = ext->find((int32_t)(int64_t)o2.imm);
            if (ei2 >= 0) {
                uint8_t k2 = ext->kind[ei2];
                bool st_ok = (op64 && o2.op == IR_MOV_MR64) ||
                             (!op64 && o2.op == IR_MOV_MR32 && (k2 == 3u || k2 == 4u || k2 == 11u || k2 == 12u)) ||
                             (!op64 && o2.op == IR_MOV_MR64 && (k2 == 1u || k2 == 2u || k2 == 11u));
                if (st_ok &&
                    a64_reg_dead_next(i + 3u, n, ops, r1) &&
                    a64_reg_dead_next(i + 3u, n, ops, r2)) {
                    emit_sh(ext->a64_reg[ei2]);
                    return 3u;
                }
            }
        }
        bool o2_mov = (o2.op == IR_MOV_RR64 || (!op64 && o2.op == IR_MOV_RR32));
        bool o2_sxd = (!op64 && o2.op == IR_MOVSXD_RR);
        if ((o2_mov || o2_sxd) && (o2.flags & 0x31u) == 0u && (o2.r2 & 15u) == r1) {
            uint8_t dst = o2.r1 & 15u, xd = x64_to_a64_reg(dst);
            if (xd != A64_SP &&
                (dst == r1 || a64_reg_dead_next(i + 3u, n, ops, r1)) &&
                (dst == r2 || a64_reg_dead_next(i + 3u, n, ops, r2))) {
                emit_sh(xd);
                if (o2_sxd && !a64_is_32bit_only_consumer(i + 3u, n, ops, dst)) {
                    a.sxtw64(xd, xd);
                }
                return 3u;
            }
        }
    }
    uint8_t xd = x64_to_a64_reg(r1);
    if (xd != A64_SP && !next_reads_flags(i + 2u) &&
        (r1 == tmp || a64_reg_dead_next(i + 2u, n, ops, tmp)) &&
        a64_reg_dead_next(i + 2u, n, ops, d_tmp)) {
        emit_sh(xd);
        return 2u;
    }
    return 0u;
}

__device__ __noinline__ bool a64_try_emit_ext_use_arm64(
    uint32_t j, uint32_t n, const IrOp* __restrict__ ops, Arm64Asm& a,
    uint32_t sp_fsz, const A64ExtRegs* ext, uint8_t tmp, uint8_t xe, bool is64_val,
    bool check_dead = true, bool* out_ovw_tmp = nullptr)
{
    const IrOp& o1 = ops[j];
    if (out_ovw_tmp) *out_ovw_tmp = false;
    auto fix_fp_base = [&](uint8_t base, int32_t off, uint8_t& out_base, int32_t& out_off) {
        if (sp_fsz > 0u && base == A64_FP && off < -256) {
            int32_t soff = (int32_t)sp_fsz + off;
            if (soff >= 0) { out_base = A64_SP; out_off = soff; return; }
        }
        out_base = base;
        out_off  = off;
    };
    auto next_reads_flags = [&](uint32_t after_idx) -> bool {
        while (after_idx < n && ops[after_idx].op == IR_NOP) after_idx++;
        if (after_idx >= n) return false;
        uint8_t nop = ops[after_idx].op;
        return (nop == IR_JCC || nop == IR_SETCC);
    };
    // 1b: CMP_RR / TEST_RR
    if (o1.op == IR_CMP_RR64 || o1.op == IR_CMP_RR32 || o1.op == IR_TEST_RR64 || o1.op == IR_TEST_RR32) {
        bool op64 = (o1.op == IR_CMP_RR64 || o1.op == IR_TEST_RR64);
        if ((!op64 || is64_val) && ((o1.r1 & 15u) == tmp || (o1.r2 & 15u) == tmp) &&
            (!check_dead || a64_reg_dead_next(j + 1u, n, ops, tmp))) {
            uint8_t xr1 = ((o1.r1 & 15u) == tmp) ? xe : x64_to_a64_reg(o1.r1);
            uint8_t xr2 = ((o1.r2 & 15u) == tmp) ? xe : x64_to_a64_reg(o1.r2);
            if (xr1 != A64_SP && xr2 != A64_SP) {
                if (o1.op == IR_CMP_RR64 || o1.op == IR_CMP_RR32) a.subs_rr(op64, A64_ZR, xr1, xr2);
                else                                              a.ands_rr(op64, A64_ZR, xr1, xr2);
                return true;
            }
        }
    }
    // 1c: CMP_RI
    if ((o1.op == IR_CMP_RI64 || o1.op == IR_CMP_RI32) && (o1.r1 & 15u) == tmp &&
        (o1.op == IR_CMP_RI32 || is64_val) && (!check_dead || a64_reg_dead_next(j + 1u, n, ops, tmp))) {
        bool op64 = (o1.op == IR_CMP_RI64);
        int64_t sd = (int64_t)(int32_t)o1.imm;
        if (sd >= 0 && sd < 4096) { a.subs_imm(op64, A64_ZR, xe, (uint32_t)sd); return true; }
        if (sd < 0 && sd > -4096) { a.adds_imm(op64, A64_ZR, xe, (uint32_t)(-sd)); return true; }
    }
    // 1d: ALU_RR dst, tmp (dst != tmp)
    if ((o1.op == IR_ADD_RR64 || o1.op == IR_SUB_RR64 || o1.op == IR_AND_RR64 ||
         o1.op == IR_OR_RR64  || o1.op == IR_XOR_RR64 || o1.op == IR_IMUL_RR64 ||
         o1.op == IR_ADD_RR32 || o1.op == IR_SUB_RR32 || o1.op == IR_AND_RR32 ||
         o1.op == IR_OR_RR32  || o1.op == IR_XOR_RR32 || o1.op == IR_IMUL_RR32) &&
        (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp && !next_reads_flags(j + 1u) &&
        (!check_dead || a64_reg_dead_next(j + 1u, n, ops, tmp))) {
        bool op64 = (o1.op == IR_ADD_RR64 || o1.op == IR_SUB_RR64 || o1.op == IR_AND_RR64 ||
                     o1.op == IR_OR_RR64  || o1.op == IR_XOR_RR64 || o1.op == IR_IMUL_RR64);
        uint8_t xd = x64_to_a64_reg(o1.r1);
        if ((!op64 || is64_val) && xd != A64_SP) {
            a64_emit_alu3(o1, xd, xd, xe, a);
            return true;
        }
    }
    // 1d-self (Wave 35): ALU3 tmp, [other/imm/cl] (r1 == tmp, overwrites tmp!) -> 1-insn ALU xtmp, xe, ...
    {
        bool alu64 = false, alu_r2 = false, alu_cl = false;
        if (a64_is_alu3_op(o1.op, alu64, alu_r2, alu_cl) && (o1.r1 & 15u) == tmp &&
            (!alu64 || is64_val) && !next_reads_flags(j + 1u)) {
            uint8_t xd = x64_to_a64_reg(tmp);
            uint8_t xm = 0u;
            if (alu_r2) xm = ((o1.r2 & 15u) == tmp) ? xe : x64_to_a64_reg(o1.r2);
            else if (alu_cl) xm = (RCX == tmp) ? xe : x64_to_a64_reg(RCX);
            if (xd != A64_SP && ((!alu_r2 && !alu_cl) || xm != A64_SP)) {
                a64_emit_alu3(o1, xd, xe, xm, a);
                if (out_ovw_tmp) *out_ovw_tmp = true;
                return true;
            }
        }
    }
    // 1e: LOAD dst, [tmp + disp]
    if (is64_val && (o1.op == IR_MOV_RM64 || o1.op == IR_MOV_RM32 || o1.op == IR_MOVSXD_RM ||
                     o1.op == IR_MOVZX_RM16 || o1.op == IR_MOVSX_RM16 ||
                     o1.op == IR_MOVZX_RM8 || o1.op == IR_MOVSX_RM8) &&
        (o1.r2 & 15u) == tmp) {
        uint8_t dst = o1.r1 & 15u, xd = x64_to_a64_reg(dst);
        int32_t d1 = (int32_t)(int64_t)o1.imm;
        if (xd != A64_SP && (dst == tmp || !check_dead || a64_reg_dead_next(j + 1u, n, ops, tmp))) {
            if      (o1.op == IR_MOV_RM64)   a.ldr64(xd, xe, d1);
            else if (o1.op == IR_MOV_RM32)   a.ldr32(xd, xe, d1);
            else if (o1.op == IR_MOVSXD_RM)  a.ldrsw(xd, xe, d1);
            else if (o1.op == IR_MOVZX_RM16) a.ldrh(xd, xe, d1);
            else if (o1.op == IR_MOVSX_RM16) a.ldrsh64(xd, xe, d1);
            else if (o1.op == IR_MOVZX_RM8)  a.ldrb(xd, xe, d1);
            else                             a.ldrsb64(xd, xe, d1);
            if (out_ovw_tmp) *out_ovw_tmp = (dst == tmp);
            return true;
        }
    }
    // 1f: STORE [tmp + disp], val
    if (is64_val && (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 ||
                     o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
        (o1.r1 & 15u) == tmp && (o1.r2 & 15u) != tmp &&
        (!check_dead || a64_reg_dead_next(j + 1u, n, ops, tmp))) {
        uint8_t xv = x64_to_a64_reg(o1.r2);
        int32_t d1 = (int32_t)(int64_t)o1.imm;
        if (xv != A64_SP) {
            if      (o1.op == IR_MOV_MR64) a.str64(xv, xe, d1);
            else if (o1.op == IR_MOV_MR32) a.str32(xv, xe, d1);
            else if (o1.op == IR_MOV_MR16) a.strh(xv, xe, d1);
            else                           a.strb(xv, xe, d1);
            return true;
        }
    }
    // 1h: MOV_RR64/32 dst, tmp (dst != tmp so it actually saves a mov)
    if ((o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) && (o1.r2 & 15u) == tmp &&
        (o1.r1 & 15u) != tmp && (o1.op == IR_MOV_RR32 || is64_val) &&
        (!check_dead || a64_reg_dead_next(j + 1u, n, ops, tmp))) {
        uint8_t xd = x64_to_a64_reg(o1.r1);
        if (xd != A64_SP) {
            a.mov_rr(o1.op == IR_MOV_RR64, xd, xe);
            return true;
        }
    }
    // 1k: ext_store [RBP, ext2], tmp
    if (ext && (o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32) &&
        (o1.r1 & 15u) == RBP && (o1.r2 & 15u) == tmp && (int32_t)(int64_t)o1.imm < 0 &&
        (!check_dead || a64_reg_dead_next(j + 1u, n, ops, tmp))) {
        int ei2 = ext->find((int32_t)(int64_t)o1.imm);
        if (ei2 >= 0) {
            uint8_t k2 = ext->kind[ei2];
            bool ok64 = (o1.op == IR_MOV_MR64 && is64_val);
            bool ok32 = (o1.op == IR_MOV_MR32 && (k2 == 3u || k2 == 4u || k2 == 12u));
            if (ok64 || ok32) {
                a.mov_rr(ok64, ext->a64_reg[ei2], xe);
                return true;
            }
        }
    }
    // 1l: STORE [base + disp], tmp (non-ext)
    if ((o1.op == IR_MOV_MR64 || o1.op == IR_MOV_MR32 ||
         o1.op == IR_MOV_MR16 || o1.op == IR_MOV_MR8) &&
        (o1.r2 & 15u) == tmp && (o1.r1 & 15u) != tmp &&
        (o1.op != IR_MOV_MR64 || is64_val) &&
        (!check_dead || a64_reg_dead_next(j + 1u, n, ops, tmp))) {
        uint8_t base = o1.r1 & 15u, xb = x64_to_a64_reg(base);
        int32_t d1 = (int32_t)(int64_t)o1.imm;
        bool is_ext_dst = (ext && xb == A64_FP && d1 < 0 && ext->find(d1) >= 0);
        if (!is_ext_dst) {
            uint8_t mb; int32_t mo; fix_fp_base(xb, d1, mb, mo);
            if      (o1.op == IR_MOV_MR64) a.str64(xe, mb, mo);
            else if (o1.op == IR_MOV_MR32) a.str32(xe, mb, mo);
            else if (o1.op == IR_MOV_MR16) a.strh(xe, mb, mo);
            else                           a.strb(xe, mb, mo);
            return true;
        }
    }
    // 1m: MOVSXD/SX/ZX dst, tmp
    if ((o1.op == IR_MOVSXD_RR || o1.op == IR_MOVSX_RR8 || o1.op == IR_MOVZX_RR8 ||
         o1.op == IR_MOVSX_RR16 || o1.op == IR_MOVZX_RR16) &&
        (o1.r2 & 15u) == tmp) {
        uint8_t dst = o1.r1 & 15u, xd = x64_to_a64_reg(dst);
        if (xd != A64_SP && (dst == tmp || !check_dead || a64_reg_dead_next(j + 1u, n, ops, tmp))) {
            if (o1.op == IR_MOVSXD_RR) {
                if (a64_is_32bit_only_consumer(j + 1u, n, ops, dst)) a.mov_rr(false, xd, xe);
                else a.sxtw64(xd, xe);
            } else if (o1.op == IR_MOVSX_RR8)  a.sxtb64(xd, xe);
            else if   (o1.op == IR_MOVZX_RR8)  a.uxtb32(xd, xe);
            else if   (o1.op == IR_MOVSX_RR16) a.sxth64(xd, xe);
            else                               a.uxth32(xd, xe);
            if (out_ovw_tmp) *out_ovw_tmp = (dst == tmp);
            return true;
        }
    }
    // 1n: IR_LEA dst, [tmp + disp]
    if (is64_val && o1.op == IR_LEA && (o1.r2 & 15u) == tmp) {
        uint8_t dst = o1.r1 & 15u, xd = x64_to_a64_reg(dst);
        if (xd != A64_SP && (dst == tmp || !check_dead || a64_reg_dead_next(j + 1u, n, ops, tmp))) {
            a.add_any_imm(true, xd, xe, (int32_t)(int64_t)o1.imm);
            if (out_ovw_tmp) *out_ovw_tmp = (dst == tmp);
            return true;
        }
    }
    return false;
}

__device__ __noinline__ bool a64_try_defer_ext_load(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* __restrict__ ops,
    uint32_t sp_fsz, const A64ExtRegs* ext, A64DeferredExt& def)
{
    if (def.tmp != 0xFFu || !ext || ext->n <= 0 || i + 1u >= c_e) return false;
    const IrOp& o0 = ops[i];
    if ((o0.flags & 0x30u) != 0u || (o0.r2 & 15u) != RBP) return false;
    int32_t off = (int32_t)(int64_t)o0.imm;
    if (off >= 0) return false;
    int ei = ext->find(off);
    if (ei < 0) return false;
    uint8_t k = ext->kind[ei];
    bool is64_val = (o0.op == IR_MOV_RM64 && (k == 1u || k == 11u)) ||
                    (o0.op == IR_MOVSXD_RM && k == 2u) ||
                    (o0.op == IR_MOVSX_RM8 && k == 6u) ||
                    (o0.op == IR_MOVSX_RM16 && k == 9u);
    bool is32_val = (o0.op == IR_MOV_RM32 && (k == 3u || k == 4u || k == 11u || k == 12u)) ||
                    (o0.op == IR_MOVSXD_RM && (k == 2u || k == 11u || k == 12u)) ||
                    (o0.op == IR_MOVZX_RM8 && (k == 5u || k == 13u)) ||
                    (o0.op == IR_MOVZX_RM16 && (k == 8u || k == 14u));
    if (!is64_val && !is32_val) return false;
    uint8_t tmp = o0.r1 & 15u;
    if (tmp == RSP || tmp == RBP) return false;
    uint8_t xe = ext->a64_reg[ei];

    uint16_t cur_mask = 0u, best_mask = 0u;
    uint32_t best_last = 0u;
    uint32_t max_j = (i + 16u < c_e) ? (i + 16u) : c_e;
    for (uint32_t j = i + 1u; j < max_j; j++) {
        const IrOp& oj = ops[j];
        if (oj.op == IR_NOP) continue;
        if ((oj.flags & 0x31u) != 0u) break;
        Arm64Asm probe{nullptr, 0, 0, nullptr, 0, 0, false};
        bool ovw_tmp = false;
        if (a64_try_emit_ext_use_arm64(j, n, ops, probe, sp_fsz, ext, tmp, xe, is64_val, false, &ovw_tmp)) {
            bool clobbers_ext = ((oj.op == IR_MOV_MR64 || oj.op == IR_MOV_MR32) &&
                                 (oj.r1 & 15u) == RBP && (int32_t)(int64_t)oj.imm == off);
            cur_mask |= (uint16_t)(1u << (j - i));
            if (ovw_tmp) {
                best_mask = cur_mask;
                best_last = j;
                break;
            }
            if (a64_reg_dead_next(j + 1u, n, ops, tmp)) {
                best_mask = cur_mask;
                best_last = j;
            }
            if (clobbers_ext) break;
            continue;
        }
        if (!a64_op_safe_skip_for_ext(oj, tmp, off)) break;
    }
    if (best_mask != 0u) {
        def.tmp = tmp;
        def.xe = xe;
        def.is64_val = is64_val ? 1u : 0u;
        def.start_idx = i;
        def.last_idx = best_last;
        def.use_mask = best_mask;
        return true;
    }
    return false;
}

__device__ __forceinline__ bool a64_extract_mov_or_zero(
    const IrOp& o, const A64ExtRegs* ext, bool& out_is64, uint8_t& out_rd, uint8_t& out_rs)
{
    uint8_t op = o.op;
    if (op == IR_MOV_RR64 || op == IR_MOV_RR32) {
        out_is64 = (op == IR_MOV_RR64);
        out_rd = x64_to_a64_reg(o.r1);
        out_rs = x64_to_a64_reg(o.r2);
        return (out_rd != A64_SP && out_rs != A64_SP);
    }
    if ((op == IR_MOV_RI64 || op == IR_MOV_RI32) && o.imm == 0ULL) {
        out_is64 = (op == IR_MOV_RI64);
        out_rd = x64_to_a64_reg(o.r1);
        out_rs = 31u; // XZR / WZR
        return (out_rd != A64_SP);
    }
    if ((op == IR_XOR_RR64 || op == IR_XOR_RR32) && (o.r1 & 15u) == (o.r2 & 15u)) {
        out_is64 = (op == IR_XOR_RR64);
        out_rd = x64_to_a64_reg(o.r1);
        out_rs = 31u; // XZR / WZR
        return (out_rd != A64_SP);
    }
    // Wave 27: Ext-reg promoted RBP load/store acts as a direct register move!
    if (ext && ext->n > 0 && (o.flags & 0x30u) == 0u) {
        int32_t off = (int32_t)(int64_t)o.imm;
        if (off < 0) {
            if ((o.r2 & 15u) == RBP &&
                (op == IR_MOV_RM64 || op == IR_MOV_RM32 || op == IR_MOVSXD_RM ||
                 op == IR_MOVSX_RM8 || op == IR_MOVSX_RM16 ||
                 op == IR_MOVZX_RM8 || op == IR_MOVZX_RM16)) {
                int ei = ext->find(off);
                if (ei >= 0) {
                    uint8_t k = ext->kind[ei];
                    bool is64_v = (op == IR_MOV_RM64 && (k == 1u || k == 11u)) ||
                                  (op == IR_MOVSXD_RM && k == 2u) ||
                                  (op == IR_MOVSX_RM8 && k == 6u) ||
                                  (op == IR_MOVSX_RM16 && k == 9u);
                    bool is32_v = (op == IR_MOV_RM32 && (k == 3u || k == 4u || k == 11u || k == 12u)) ||
                                  (op == IR_MOVZX_RM8 && (k == 5u || k == 13u)) ||
                                  (op == IR_MOVZX_RM16 && (k == 8u || k == 14u));
                    if (is64_v || is32_v) {
                        out_is64 = is64_v;
                        out_rd = x64_to_a64_reg(o.r1);
                        out_rs = ext->a64_reg[ei];
                        return (out_rd != A64_SP);
                    }
                }
            } else if ((o.r1 & 15u) == RBP && (op == IR_MOV_MR64 || op == IR_MOV_MR32)) {
                int ei = ext->find(off);
                if (ei >= 0) {
                    uint8_t k = ext->kind[ei];
                    bool ok64 = (op == IR_MOV_MR64 && (k == 1u || k == 11u));
                    bool ok32 = (op == IR_MOV_MR32 && (k == 3u || k == 4u || k == 12u));
                    if (ok64 || ok32) {
                        out_is64 = ok64;
                        out_rd = ext->a64_reg[ei];
                        out_rs = x64_to_a64_reg(o.r2);
                        return (out_rs != A64_SP);
                    }
                }
            }
        }
    }
    return false;
}

__device__ __noinline__ uint32_t try_emit_csel_arm64(
    uint32_t i, uint32_t c_e, uint32_t n, const IrOp* __restrict__ ops, Arm64Asm& a,
    const A64ExtRegs* ext)
{
    const IrOp& o0 = ops[i];
    if (o0.op != IR_JCC) return 0u;
    uint32_t tgt = (uint32_t)o0.imm;
    uint8_t cond = x64_cc_to_a64(o0.r1);

    // Wave 26 6-op Branchless ALU+CSEL:
    //   JCC cc, i+5; MOV_RR tmp, a; <ALU3 tmp, ...>; MOV_RR dst, tmp; JMP i+6; MOV/ZERO dst, else_src
    // -> 2 branchless insns: ALU3 A64_IP0, xa, xm; CSEL xdst, xelse, A64_IP0, cc
    if (i + 5u < c_e && tgt == i + 5u && (ops[i + 5u].flags & 5u) == 5u &&
        (ops[i + 1u].flags & 1u) == 0u && (ops[i + 2u].flags & 1u) == 0u &&
        (ops[i + 3u].flags & 1u) == 0u && (ops[i + 4u].flags & 1u) == 0u) {
        const IrOp& o1 = ops[i + 1u];
        const IrOp& o2 = ops[i + 2u];
        const IrOp& o3 = ops[i + 3u];
        const IrOp& o4 = ops[i + 4u];
        const IrOp& o5 = ops[i + 5u];
        if (o4.op == IR_JMP && (uint32_t)o4.imm == i + 6u &&
            (o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32) &&
            (o3.op == IR_MOV_RR64 || o3.op == IR_MOV_RR32)) {
            uint8_t tmp = o1.r1 & 15u, dst = o3.r1 & 15u;
            bool alu64 = false, alu_r2 = false, alu_cl = false;
            bool is64_e = false; uint8_t rd_e = 0, rs_e = 0;
            if (a64_is_alu3_op(o2.op, alu64, alu_r2, alu_cl) &&
                (o2.r1 & 15u) == tmp && (o3.r2 & 15u) == tmp &&
                (o1.op == IR_MOV_RR64 || !alu64) &&
                (o3.op == IR_MOV_RR64 || !alu64) &&
                a64_extract_mov_or_zero(o5, ext, is64_e, rd_e, rs_e) &&
                rd_e == x64_to_a64_reg(dst) &&
                (alu64 == is64_e || (rs_e == 31u && alu64)) &&
                (dst == tmp || a64_reg_dead_next(i + 6u, n, ops, tmp))) {
                bool imm_ok = !((o2.op == IR_ADD_RI64 || o2.op == IR_SUB_RI64 ||
                                 o2.op == IR_ADD_RI32 || o2.op == IR_SUB_RI32)) ||
                              ((int32_t)(int64_t)o2.imm > -4096 && (int32_t)(int64_t)o2.imm < 4096);
                uint8_t xa = x64_to_a64_reg(o1.r2);
                uint8_t xm = alu_r2 ? (((o2.r2 & 15u) == tmp) ? xa : x64_to_a64_reg(o2.r2))
                                    : (alu_cl ? ((RCX == tmp) ? xa : x64_to_a64_reg(RCX)) : 0u);
                if (imm_ok && xa != A64_SP && ((!alu_r2 && !alu_cl) || xm != A64_SP)) {
                    bool out64 = alu64 && (o3.op == IR_MOV_RR64);
                    a64_emit_alu3(o2, A64_IP0, xa, xm, a);
                    a.csel(out64, rd_e, rs_e, A64_IP0, cond);
                    return 6u;
                }
            }
        }
    }

    // 5-op CSNEG: JCC cc, i+4; MOV dst, src; NEG dst; JMP i+5; MOV dst, src  (abs64 / abs32!)
    if (i + 4u < c_e && tgt == i + 4u && (ops[i + 4u].flags & 5u) == 5u &&
        (ops[i + 1u].flags & 1u) == 0u && (ops[i + 2u].flags & 1u) == 0u && (ops[i + 3u].flags & 1u) == 0u) {
        const IrOp& o1 = ops[i + 1u];
        const IrOp& o2 = ops[i + 2u];
        const IrOp& o3 = ops[i + 3u];
        const IrOp& o4 = ops[i + 4u];
        if (o3.op == IR_JMP && (uint32_t)o3.imm == i + 5u &&
            ((o1.op == IR_MOV_RR64 && o2.op == IR_NEG64 && o4.op == IR_MOV_RR64) ||
             (o1.op == IR_MOV_RR32 && o2.op == IR_NEG32 && o4.op == IR_MOV_RR32)) &&
            (o1.r1 & 15u) == (o2.r1 & 15u) &&
            (o1.r1 & 15u) == (o4.r1 & 15u) &&
            (o1.r2 & 15u) == (o4.r2 & 15u)) {
            uint8_t rd = x64_to_a64_reg(o1.r1);
            uint8_t rs = x64_to_a64_reg(o1.r2);
            if (rd != A64_SP && rs != A64_SP) {
                a.csneg(o1.op == IR_MOV_RR64, rd, rs, rs, cond);
                return 5u;
            }
        }
        // Wave 25 5-op Branchless ALU+CSEL: JCC cc, i+4; MOV_RR dst, a; <ALU3 dst, ...>; JMP i+5; MOV/ZERO dst, else_src
        // -> 2 branchless insns: ALU3 A64_IP0, xa, xm; CSEL xdst, xelse, A64_IP0, cc
        if (o3.op == IR_JMP && (uint32_t)o3.imm == i + 5u &&
            (o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32)) {
            bool alu64 = false, alu_r2 = false, alu_cl = false;
            bool is64_e = false; uint8_t rd_e = 0, rs_e = 0;
            if (a64_is_alu3_op(o2.op, alu64, alu_r2, alu_cl) &&
                (o1.r1 & 15u) == (o2.r1 & 15u) &&
                (o1.op == IR_MOV_RR64 || !alu64) &&
                a64_extract_mov_or_zero(o4, ext, is64_e, rd_e, rs_e) &&
                rd_e == x64_to_a64_reg(o1.r1) && (alu64 == is64_e || (rs_e == 31u && alu64))) {
                bool imm_ok = !((o2.op == IR_ADD_RI64 || o2.op == IR_SUB_RI64 ||
                                 o2.op == IR_ADD_RI32 || o2.op == IR_SUB_RI32)) ||
                              ((int32_t)(int64_t)o2.imm > -4096 && (int32_t)(int64_t)o2.imm < 4096);
                uint8_t xa = x64_to_a64_reg(o1.r2);
                uint8_t xm = alu_r2 ? (((o2.r2 & 15u) == (o1.r1 & 15u)) ? xa : x64_to_a64_reg(o2.r2))
                                    : (alu_cl ? ((RCX == (o1.r1 & 15u)) ? xa : x64_to_a64_reg(RCX)) : 0u);
                if (imm_ok && xa != A64_SP && ((!alu_r2 && !alu_cl) || xm != A64_SP)) {
                    a64_emit_alu3(o2, A64_IP0, xa, xm, a);
                    a.csel(alu64, rd_e, rs_e, A64_IP0, cond);
                    return 5u;
                }
            }
        }
    }

    // Wave 45 symmetric 5-op Branchless Else-Side ALU+CSEL:
    //   JCC cc, i+3; MOV/ZERO dst, then_src; JMP i+5; MOV_RR dst, a; <ALU3 dst, ...>
    // -> 2 branchless insns: ALU3 A64_IP0, xa, xm; CSEL xdst, A64_IP0, xthen, cc
    if (i + 4u < c_e && tgt == i + 3u && (ops[i + 3u].flags & 5u) == 5u &&
        (ops[i + 1u].flags & 1u) == 0u && (ops[i + 2u].flags & 1u) == 0u && (ops[i + 4u].flags & 1u) == 0u) {
        const IrOp& o1 = ops[i + 1u];
        const IrOp& o2 = ops[i + 2u];
        const IrOp& o3 = ops[i + 3u];
        const IrOp& o4 = ops[i + 4u];
        if (o2.op == IR_JMP && (uint32_t)o2.imm == i + 5u &&
            (o3.op == IR_MOV_RR64 || o3.op == IR_MOV_RR32)) {
            bool alu64 = false, alu_r2 = false, alu_cl = false;
            bool is64_t = false; uint8_t rd_t = 0, rs_t = 0;
            if (a64_is_alu3_op(o4.op, alu64, alu_r2, alu_cl) &&
                (o3.r1 & 15u) == (o4.r1 & 15u) &&
                (o3.op == IR_MOV_RR64 || !alu64) &&
                a64_extract_mov_or_zero(o1, ext, is64_t, rd_t, rs_t) &&
                rd_t == x64_to_a64_reg(o3.r1) && (alu64 == is64_t || (rs_t == 31u && alu64))) {
                bool imm_ok = !((o4.op == IR_ADD_RI64 || o4.op == IR_SUB_RI64 ||
                                 o4.op == IR_ADD_RI32 || o4.op == IR_SUB_RI32)) ||
                              ((int32_t)(int64_t)o4.imm > -4096 && (int32_t)(int64_t)o4.imm < 4096);
                uint8_t xa = x64_to_a64_reg(o3.r2);
                uint8_t xm = alu_r2 ? (((o4.r2 & 15u) == (o3.r1 & 15u)) ? xa : x64_to_a64_reg(o4.r2))
                                    : (alu_cl ? ((RCX == (o3.r1 & 15u)) ? xa : x64_to_a64_reg(RCX)) : 0u);
                if (imm_ok && xa != A64_SP && ((!alu_r2 && !alu_cl) || xm != A64_SP)) {
                    a64_emit_alu3(o4, A64_IP0, xa, xm, a);
                    a.csel(alu64, rd_t, A64_IP0, rs_t, cond);
                    return 5u;
                }
            }
        }
    }

    // 4-op CSEL / CSNEG: JCC cc, i+3; <then>; JMP i+4; <else>
    if (i + 3u < c_e && tgt == i + 3u && (ops[i + 3u].flags & 5u) == 5u &&
        (ops[i + 1u].flags & 1u) == 0u && (ops[i + 2u].flags & 1u) == 0u) {
        const IrOp& o1 = ops[i + 1u];
        const IrOp& o2 = ops[i + 2u];
        const IrOp& o3 = ops[i + 3u];
        bool is_diamond_jmp = (o2.op == IR_JMP) && (
            ((uint32_t)o2.imm == i + 4u) ||
            (i + 4u < c_e && (ops[i + 4u].flags & 1u) == 0u && ops[i + 4u].op == IR_JMP && ops[i + 4u].imm == o2.imm)
        );
        if (is_diamond_jmp) {
            // 4-op CSNEG: JCC cc, i+3; NEG dst; JMP i+4; MOV dst, dst
            if (((o1.op == IR_NEG64 && o3.op == IR_MOV_RR64) ||
                 (o1.op == IR_NEG32 && o3.op == IR_MOV_RR32)) &&
                (o1.r1 & 15u) == (o3.r1 & 15u) && (o1.r1 & 15u) == (o3.r2 & 15u)) {
                uint8_t rd = x64_to_a64_reg(o1.r1);
                if (rd != A64_SP) {
                    a.csneg(o1.op == IR_NEG64, rd, rd, rd, cond);
                    return 4u;
                }
            }
            // 4-op CSET: JCC cc, i+3; MOV dst, 1; JMP i+4; MOV/XOR dst, 0 (or swapped 0/1)
            {
                auto is_const0 = [](const IrOp& x) -> bool {
                    return ((x.op == IR_MOV_RI32 || x.op == IR_MOV_RI64) && x.imm == 0ULL) ||
                           ((x.op == IR_XOR_RR32 || x.op == IR_XOR_RR64) && (x.r1 & 15u) == (x.r2 & 15u));
                };
                auto is_const1 = [](const IrOp& x) -> bool {
                    return (x.op == IR_MOV_RI32 || x.op == IR_MOV_RI64) && x.imm == 1ULL;
                };
                if ((o1.r1 & 15u) == (o3.r1 & 15u)) {
                    uint8_t rd = x64_to_a64_reg(o1.r1);
                    if (rd != A64_SP) {
                        if (is_const1(o1) && is_const0(o3)) { a.cset(rd, cond ^ 1u); return 4u; }
                        if (is_const0(o1) && is_const1(o3)) { a.cset(rd, cond);      return 4u; }
                    }
                }
            }
            // 4-op CSEL: JCC cc, i+3; MOV/ZERO dst, then; JMP i+4; MOV/ZERO dst, else
            bool is64_t = false, is64_e = false;
            uint8_t rd_t = 0, rs_t = 0, rd_e = 0, rs_e = 0;
            bool ok_t = a64_extract_mov_or_zero(o1, ext, is64_t, rd_t, rs_t);
            bool ok_e = a64_extract_mov_or_zero(o3, ext, is64_e, rd_e, rs_e);
            if (ok_t && ok_e && rd_t == rd_e) {
                // Zero-register (XZR/WZR) is width-compatible with 64-bit MOV_RR64
                if (is64_t == is64_e) {
                    a.csel(is64_t, rd_t, rs_e, rs_t, cond);
                    return 4u;
                } else if (rs_t == 31u && is64_e) {
                    a.csel(true, rd_t, rs_e, 31u, cond);
                    return 4u;
                } else if (rs_e == 31u && is64_t) {
                    a.csel(true, rd_t, 31u, rs_t, cond);
                    return 4u;
                }
            }
            // Wave 22: 4-op CSEL with 1-instruction immediate on one side + reg/zero on the other
            auto is_1insn_imm = [](const IrOp& op, bool& out_is64, uint8_t& out_rd, uint64_t& out_imm) -> bool {
                if (op.op != IR_MOV_RI64 && op.op != IR_MOV_RI32) return false;
                uint8_t rd = x64_to_a64_reg(op.r1);
                if (rd == A64_SP) return false;
                uint64_t v = (op.op == IR_MOV_RI32) ? (uint64_t)(uint32_t)op.imm : op.imm;
                bool fits = (v <= 0xFFFFULL) || ((op.op == IR_MOV_RI64) ? (~v <= 0xFFFFULL) : (((~v) & 0xFFFFFFFFULL) <= 0xFFFFULL));
                if (!fits) return false;
                out_is64 = (op.op == IR_MOV_RI64);
                out_rd = rd;
                out_imm = v;
                return true;
            };
            bool imm64 = false; uint8_t imm_rd = 0; uint64_t imm_v = 0ULL;
            if (!ok_t && ok_e && is_1insn_imm(o1, imm64, imm_rd, imm_v) && imm_rd == rd_e &&
                (imm64 == is64_e || rs_e == 31u)) {
                bool use64 = imm64 || is64_e;
                if (use64) a.mov_imm64(A64_IP0, imm_v);
                else       a.mov_imm32(A64_IP0, (uint32_t)imm_v);
                a.csel(use64, rd_e, rs_e, A64_IP0, cond);
                return 4u;
            }
            if (ok_t && !ok_e && is_1insn_imm(o3, imm64, imm_rd, imm_v) && imm_rd == rd_t &&
                (imm64 == is64_t || rs_t == 31u)) {
                bool use64 = imm64 || is64_t;
                if (use64) a.mov_imm64(A64_IP0, imm_v);
                else       a.mov_imm32(A64_IP0, (uint32_t)imm_v);
                a.csel(use64, rd_t, A64_IP0, rs_t, cond);
                return 4u;
            }
            // Wave 27/28: 4-op CSEL/CSINC/CSINV with two 1-instruction immediates
            // Supports mixed IR_MOV_RI32 (zero-extended) + IR_MOV_RI64 (e.g. `1` vs `-1`!)
            bool imm64_t = false, imm64_e = false;
            uint8_t imm_rd_t = 0, imm_rd_e = 0;
            uint64_t imm_vt = 0ULL, imm_ve = 0ULL;
            if (!ok_t && !ok_e &&
                is_1insn_imm(o1, imm64_t, imm_rd_t, imm_vt) &&
                is_1insn_imm(o3, imm64_e, imm_rd_e, imm_ve) &&
                imm_rd_t == imm_rd_e) {
                bool use64 = imm64_t || imm64_e;
                uint64_t neg1 = use64 ? ~0ULL : 0xFFFFFFFFULL;
                // 1-insn `0 vs -1` -> csinv rd, xzr, xzr, cond (csetm!)
                if (imm_vt == 0ULL && imm_ve == neg1) {
                    a.csinv(use64, imm_rd_t, 31u, 31u, cond ^ 1u);
                    return 4u;
                }
                if (imm_ve == 0ULL && imm_vt == neg1) {
                    a.csinv(use64, imm_rd_t, 31u, 31u, cond);
                    return 4u;
                }
                // 2-insn `1 vs -1` -> mov rd, #1; csinv rd, rd, xzr, cond!
                if (imm_vt == 1ULL && imm_ve == neg1) {
                    if (use64) a.mov_imm64(imm_rd_t, 1ULL);
                    else       a.mov_imm32(imm_rd_t, 1u);
                    a.csinv(use64, imm_rd_t, imm_rd_t, 31u, cond ^ 1u);
                    return 4u;
                }
                if (imm_ve == 1ULL && imm_vt == neg1) {
                    if (use64) a.mov_imm64(imm_rd_t, 1ULL);
                    else       a.mov_imm32(imm_rd_t, 1u);
                    a.csinv(use64, imm_rd_t, imm_rd_t, 31u, cond);
                    return 4u;
                }
                if (imm_vt == imm_ve + 1ULL) {
                    if (use64) a.mov_imm64(A64_IP0, imm_ve);
                    else       a.mov_imm32(A64_IP0, (uint32_t)imm_ve);
                    a.csinc(use64, imm_rd_t, A64_IP0, A64_IP0, cond);
                    return 4u;
                }
                if (imm_ve == imm_vt + 1ULL) {
                    if (use64) a.mov_imm64(A64_IP0, imm_vt);
                    else       a.mov_imm32(A64_IP0, (uint32_t)imm_vt);
                    a.csinc(use64, imm_rd_t, A64_IP0, A64_IP0, cond ^ 1u);
                    return 4u;
                }
                if (use64) { a.mov_imm64(A64_IP0, imm_vt); a.mov_imm64(A64_IP1, imm_ve); }
                else       { a.mov_imm32(A64_IP0, (uint32_t)imm_vt); a.mov_imm32(A64_IP1, (uint32_t)imm_ve); }
                a.csel(use64, imm_rd_t, A64_IP1, A64_IP0, cond);
                return 4u;
            }
            // Wave 25 4-op Branchless ALU+CSEL: JCC cc, i+3; <ALU3 dst, ...>; JMP i+4; MOV/ZERO dst, else_src
            if (!ok_t && ok_e) {
                bool alu64 = false, alu_r2 = false, alu_cl = false;
                if (a64_is_alu3_op(o1.op, alu64, alu_r2, alu_cl) &&
                    rd_e == x64_to_a64_reg(o1.r1) && (alu64 == is64_e || (rs_e == 31u && alu64))) {
                    bool imm_ok = !((o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64 ||
                                     o1.op == IR_ADD_RI32 || o1.op == IR_SUB_RI32)) ||
                                  ((int32_t)(int64_t)o1.imm > -4096 && (int32_t)(int64_t)o1.imm < 4096);
                    uint8_t xm = alu_r2 ? x64_to_a64_reg(o1.r2) : (alu_cl ? x64_to_a64_reg(RCX) : 0u);
                    if (imm_ok && ((!alu_r2 && !alu_cl) || xm != A64_SP)) {
                        a64_emit_alu3(o1, A64_IP0, rd_e, xm, a);
                        a.csel(alu64, rd_e, rs_e, A64_IP0, cond);
                        return 4u;
                    }
                }
            }
            // Wave 33 symmetric 4-op Branchless MOV+ALU+CSEL: JCC cc, i+3; MOV/ZERO dst, then_src; JMP i+4; <ALU3 dst, ...>
            if (ok_t && !ok_e) {
                bool alu64 = false, alu_r2 = false, alu_cl = false;
                if (a64_is_alu3_op(o3.op, alu64, alu_r2, alu_cl) &&
                    rd_t == x64_to_a64_reg(o3.r1) && (alu64 == is64_t || (rs_t == 31u && alu64))) {
                    bool imm_ok = !((o3.op == IR_ADD_RI64 || o3.op == IR_SUB_RI64 ||
                                     o3.op == IR_ADD_RI32 || o3.op == IR_SUB_RI32)) ||
                                  ((int32_t)(int64_t)o3.imm > -4096 && (int32_t)(int64_t)o3.imm < 4096);
                    uint8_t xm = alu_r2 ? x64_to_a64_reg(o3.r2) : (alu_cl ? x64_to_a64_reg(RCX) : 0u);
                    if (imm_ok && ((!alu_r2 && !alu_cl) || xm != A64_SP)) {
                        a64_emit_alu3(o3, A64_IP0, rd_t, xm, a);
                        a.csel(alu64, rd_t, A64_IP0, rs_t, cond);
                        return 4u;
                    }
                }
            }
            // Wave 45: 4-op 2-sided ALU3 diamond: JCC cc, i+3; <ALU3_1 dst>; JMP i+4; <ALU3_2 dst>
            if (!ok_t && !ok_e && (o1.r1 & 15u) == (o3.r1 & 15u)) {
                bool a64_1 = false, r2_1 = false, cl_1 = false;
                bool a64_2 = false, r2_2 = false, cl_2 = false;
                bool no_logic_imm2 = (o3.op != IR_AND_RI64 && o3.op != IR_OR_RI64 && o3.op != IR_XOR_RI64 &&
                                      o3.op != IR_AND_RI32 && o3.op != IR_OR_RI32 && o3.op != IR_XOR_RI32);
                if (no_logic_imm2 && a64_is_alu3_op(o1.op, a64_1, r2_1, cl_1) &&
                    a64_is_alu3_op(o3.op, a64_2, r2_2, cl_2) && a64_1 == a64_2) {
                    bool iok1 = !((o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64 || o1.op == IR_ADD_RI32 || o1.op == IR_SUB_RI32)) ||
                                ((int32_t)(int64_t)o1.imm > -4096 && (int32_t)(int64_t)o1.imm < 4096);
                    bool iok2 = !((o3.op == IR_ADD_RI64 || o3.op == IR_SUB_RI64 || o3.op == IR_ADD_RI32 || o3.op == IR_SUB_RI32)) ||
                                ((int32_t)(int64_t)o3.imm > -4096 && (int32_t)(int64_t)o3.imm < 4096);
                    uint8_t rd  = x64_to_a64_reg(o1.r1);
                    uint8_t xm1 = r2_1 ? x64_to_a64_reg(o1.r2) : (cl_1 ? x64_to_a64_reg(RCX) : 0u);
                    uint8_t xm2 = r2_2 ? x64_to_a64_reg(o3.r2) : (cl_2 ? x64_to_a64_reg(RCX) : 0u);
                    if (iok1 && iok2 && rd != A64_SP &&
                        ((!r2_1 && !cl_1) || xm1 != A64_SP) && ((!r2_2 && !cl_2) || xm2 != A64_SP)) {
                        a64_emit_alu3(o1, A64_IP0, rd, xm1, a);
                        a64_emit_alu3(o3, A64_IP1, rd, xm2, a);
                        a.csel(a64_1, rd, A64_IP1, A64_IP0, cond);
                        return 4u;
                    }
                }
            }
        }
    }

    // 2-op half-diamond: JCC cc, i+2; <single-op on dst> -> CSEL / CSINC / CSNEG / CSINV
    if (i + 2u < c_e && tgt == i + 2u && (ops[i + 1u].flags & 0x31u) == 0u) {
        const IrOp& o1 = ops[i + 1u];
        const IrOp& o2 = ops[i + 2u];
        bool safe_flags = (o2.op != IR_JCC && o2.op != IR_SETCC);
        bool is64_t = false; uint8_t rd_t = 0, rs_t = 0;
        if (a64_extract_mov_or_zero(o1, ext, is64_t, rd_t, rs_t) &&
            (is64_t || o1.op == IR_MOV_RR32 || o1.op == IR_MOV_RI32)) {
            a.csel(is64_t, rd_t, rd_t, rs_t, cond);
            return 2u;
        }
        if (safe_flags) {
            if ((o1.op == IR_ADD_RI64 || o1.op == IR_ADD_RI32) && o1.imm == 1ULL) {
                uint8_t rd = x64_to_a64_reg(o1.r1);
                if (rd != A64_SP) { a.csinc(o1.op == IR_ADD_RI64, rd, rd, rd, cond); return 2u; }
            } else if (o1.op == IR_NEG64 || o1.op == IR_NEG32) {
                uint8_t rd = x64_to_a64_reg(o1.r1);
                if (rd != A64_SP) { a.csneg(o1.op == IR_NEG64, rd, rd, rd, cond); return 2u; }
            } else if (o1.op == IR_NOT64 || o1.op == IR_NOT32) {
                uint8_t rd = x64_to_a64_reg(o1.r1);
                if (rd != A64_SP) { a.csinv(o1.op == IR_NOT64, rd, rd, rd, cond); return 2u; }
            } else if (o1.op == IR_MOV_RI64 || o1.op == IR_MOV_RI32) {
                // Wave 45: 2-op half-diamond 1-insn imm: if (!cond) rd = imm -> mov ip0, #imm; csel rd, rd, ip0, cond
                uint8_t rd = x64_to_a64_reg(o1.r1);
                uint64_t v = (o1.op == IR_MOV_RI32) ? (uint64_t)(uint32_t)o1.imm : o1.imm;
                bool fits = (v <= 0xFFFFULL) || ((o1.op == IR_MOV_RI64) ? (~v <= 0xFFFFULL) : (((~v) & 0xFFFFFFFFULL) <= 0xFFFFULL));
                if (rd != A64_SP && fits) {
                    bool use64 = (o1.op == IR_MOV_RI64);
                    if (use64) a.mov_imm64(A64_IP0, v);
                    else       a.mov_imm32(A64_IP0, (uint32_t)v);
                    a.csel(use64, rd, rd, A64_IP0, cond);
                    return 2u;
                }
            } else {
                // Wave 45: 2-op half-diamond general ALU3: if (!cond) rd op= y -> alu3 ip0, rd, y; csel rd, rd, ip0, cond
                bool alu64 = false, alu_r2 = false, alu_cl = false;
                if (a64_is_alu3_op(o1.op, alu64, alu_r2, alu_cl)) {
                    bool imm_ok = !((o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64 ||
                                     o1.op == IR_ADD_RI32 || o1.op == IR_SUB_RI32)) ||
                                  ((int32_t)(int64_t)o1.imm > -4096 && (int32_t)(int64_t)o1.imm < 4096);
                    uint8_t rd = x64_to_a64_reg(o1.r1);
                    uint8_t xm = alu_r2 ? x64_to_a64_reg(o1.r2) : (alu_cl ? x64_to_a64_reg(RCX) : 0u);
                    if (imm_ok && rd != A64_SP && ((!alu_r2 && !alu_cl) || xm != A64_SP)) {
                        a64_emit_alu3(o1, A64_IP0, rd, xm, a);
                        a.csel(alu64, rd, rd, A64_IP0, cond);
                        return 2u;
                    }
                }
            }
        }
    }
    return 0u;
}

__device__ __forceinline__ bool try_emit_pair_arm64(
    uint32_t i, uint32_t c_e, const IrOp* ops, Arm64Asm& a, const A64ExtRegs* ext = nullptr)
{
    if (i + 1u >= c_e) return false;
    const IrOp& o0 = ops[i];
    const IrOp& o1 = ops[i + 1u];
    if ((o1.flags & 1u) != 0u) return false; // o1 is a branch target
    if ((o0.flags & 0x30u) != 0u || (o1.flags & 0x30u) != 0u) return false;
    if (o0.op == IR_MOV_RM64 && o1.op == IR_MOV_RM64) {
        uint8_t d0 = x64_to_a64_reg(o0.r1), s0 = x64_to_a64_reg(o0.r2);
        uint8_t d1 = x64_to_a64_reg(o1.r1), s1 = x64_to_a64_reg(o1.r2);
        int32_t disp0 = (int32_t)(int64_t)o0.imm;
        int32_t disp1 = (int32_t)(int64_t)o1.imm;
        if (s0 != s1 || d0 == d1 || d0 == s0 || d0 == A64_SP || d1 == A64_SP) return false;
        if (s0 == A64_FP && (disp0 >= 16 || disp1 >= 16)) return false;
        if (s0 == A64_FP && ext && ext->n > 0 && (ext->find(disp0) >= 0 || ext->find(disp1) >= 0)) return false;
        if (disp1 == disp0 + 8 && (disp0 & 7) == 0 && disp0 >= -512 && disp0 <= 504) {
            a.ldp64(d0, d1, s0, disp0);
            return true;
        }
        if (disp0 == disp1 + 8 && (disp1 & 7) == 0 && disp1 >= -512 && disp1 <= 504) {
            a.ldp64(d1, d0, s0, disp1);
            return true;
        }
    } else if (o0.op == IR_MOV_MR64 && o1.op == IR_MOV_MR64) {
        uint8_t b0 = x64_to_a64_reg(o0.r1), v0 = x64_to_a64_reg(o0.r2);
        uint8_t b1 = x64_to_a64_reg(o1.r1), v1 = x64_to_a64_reg(o1.r2);
        int32_t disp0 = (int32_t)(int64_t)o0.imm;
        int32_t disp1 = (int32_t)(int64_t)o1.imm;
        if (b0 != b1 || v0 == A64_SP || v1 == A64_SP) return false;
        if (b0 == A64_FP && ext && ext->n > 0 && (ext->find(disp0) >= 0 || ext->find(disp1) >= 0)) return false;
        if (disp1 == disp0 + 8 && (disp0 & 7) == 0 && disp0 >= -512 && disp0 <= 504) {
            a.stp64(v0, v1, b0, disp0);
            return true;
        }
        if (disp0 == disp1 + 8 && (disp1 & 7) == 0 && disp1 >= -512 && disp1 <= 504) {
            a.stp64(v1, v0, b0, disp1);
            return true;
        }
    } else if (o0.op == IR_MOV_RM32 && o1.op == IR_MOV_RM32) {
        uint8_t d0 = x64_to_a64_reg(o0.r1), s0 = x64_to_a64_reg(o0.r2);
        uint8_t d1 = x64_to_a64_reg(o1.r1), s1 = x64_to_a64_reg(o1.r2);
        int32_t disp0 = (int32_t)(int64_t)o0.imm, disp1 = (int32_t)(int64_t)o1.imm;
        if (s0 != s1 || d0 == d1 || d0 == s0 || d0 == A64_SP || d1 == A64_SP) return false;
        if (s0 == A64_FP && (disp0 >= 16 || disp1 >= 16)) return false;
        if (s0 == A64_FP && ext && ext->n > 0 && (ext->find(disp0) >= 0 || ext->find(disp1) >= 0)) return false;
        if (disp1 == disp0 + 4 && (disp0 & 3) == 0 && disp0 >= -256 && disp0 <= 252) { a.ldp32(d0, d1, s0, disp0); return true; }
        if (disp0 == disp1 + 4 && (disp1 & 3) == 0 && disp1 >= -256 && disp1 <= 252) { a.ldp32(d1, d0, s0, disp1); return true; }
    } else if (o0.op == IR_MOV_MR32 && o1.op == IR_MOV_MR32) {
        uint8_t b0 = x64_to_a64_reg(o0.r1), v0 = x64_to_a64_reg(o0.r2);
        uint8_t b1 = x64_to_a64_reg(o1.r1), v1 = x64_to_a64_reg(o1.r2);
        int32_t disp0 = (int32_t)(int64_t)o0.imm, disp1 = (int32_t)(int64_t)o1.imm;
        if (b0 != b1 || v0 == A64_SP || v1 == A64_SP) return false;
        if (b0 == A64_FP && ext && ext->n > 0 && (ext->find(disp0) >= 0 || ext->find(disp1) >= 0)) return false;
        if (disp1 == disp0 + 4 && (disp0 & 3) == 0 && disp0 >= -256 && disp0 <= 252) { a.stp32(v0, v1, b0, disp0); return true; }
        if (disp0 == disp1 + 4 && (disp1 & 3) == 0 && disp1 >= -256 && disp1 <= 252) { a.stp32(v1, v0, b0, disp1); return true; }
    }
    return false;
}

__device__ __noinline__ void arm64_find_ext_regs(
    uint32_t lane,
    const IrOp* __restrict__ ops,
    uint32_t n,
    const IrFuncMeta& fm,
    A64ExtScratch& ws,
    A64ExtRegs& out)
{
    out.n = 0; out.n_cs = 0; out.ext_save_base = 0; out.extra_fsz = 0u;
    if (n < 8u || n > 65536u) return;
    if (!(ops[0].op == IR_PUSH && (ops[0].r1 & 15u) == RBP &&
          ops[1].op == IR_MOV_RR64 && (ops[1].r1 & 15u) == RBP && (ops[1].r2 & 15u) == RSP &&
          ops[2].op == IR_PROLOGUE_SUB_RSP)) return;

    // 1. Initialize shared scratch + scan for inline asm / calls / backward-branch loops
    for (uint32_t s = lane; s < 512u; s += 32u) {
        ws.ht_disp[s] = 0; ws.ht_state[s] = 0u; ws.ht_lea_span[s] = 0;
        ws.ht_first[s] = 0xFFFFFFFFu; ws.ht_last[s] = 0u;
    }
    for (uint32_t s = lane; s < 64u; s += 32u) { ws.loop_bits[s] = 0u; ws.call_bits[s] = 0u; ws.loop_call_bits[s] = 0u; }
    if (lane == 0u) { ws.n_leas = 0u; ws.lea_ovf = 0u; }
    __syncwarp();

    bool my_bad = false, my_call = false, my_arg67 = false, my_sw_jt = false;
    uint32_t my_sw_min = 0xFFFFFFFFu, my_sw_max = 0u;
    for (uint32_t i = lane; i < n; i += 32u) {
        const IrOp& o = ops[i];
        uint8_t op = o.op;
        if (op == IR_INLINE_ASM || op == IR_RAW_BYTES) my_bad = true;
        if (op == IR_SW_JUMPTABLE || op == IR_SW_JT_DEFAULT || op == IR_SW_JT_ENTRY || op == IR_CLABEL) {
            my_sw_jt = true;
            if (i < my_sw_min) my_sw_min = i;
            if (i > my_sw_max) my_sw_max = i;
            if ((op == IR_SW_JT_DEFAULT || op == IR_SW_JT_ENTRY) && o.imm < (uint64_t)n) {
                uint32_t t = (uint32_t)o.imm;
                if (t < my_sw_min) my_sw_min = t;
                if (t > my_sw_max) my_sw_max = t;
            }
        }
        if (op == IR_CALL_SYM || op == IR_CALL_R64) {
            my_call = true;
            uint32_t cb = i >> 5;
            if (cb < 2048u) atomicOr(&ws.call_bits[cb >> 5], 1u << (cb & 31u));
        }
        if (op != IR_JMP && op != IR_JCC && op != IR_CALL_SYM && op != IR_SW_JUMPTABLE &&
            op != IR_SW_JT_DEFAULT && op != IR_SW_JT_ENTRY &&
            (o.r2 & 15u) == RBP && (int32_t)(int64_t)o.imm >= 16) my_arg67 = true;
        if ((op == IR_JMP || op == IR_JCC) && o.imm < (uint64_t)i && (i - (uint32_t)o.imm) <= 16384u) {
            uint32_t b0 = ((uint32_t)o.imm) >> 5;
            uint32_t b1 = i >> 5;
            if (b1 >= 2048u) b1 = 2047u;
            for (uint32_t b = b0; b <= b1; b++) atomicOr(&ws.loop_bits[b >> 5], 1u << (b & 31u));
        }
    }
    if (__any_sync(0xFFFFFFFFu, my_bad)) return;
    bool has_call = (__any_sync(0xFFFFFFFFu, my_call) != 0);
    bool has_arg67 = (__any_sync(0xFFFFFFFFu, my_arg67) != 0);
    bool has_sw_jt = (__any_sync(0xFFFFFFFFu, my_sw_jt) != 0);
    for (int off = 16; off > 0; off >>= 1) {
        uint32_t omin = __shfl_xor_sync(0xFFFFFFFFu, my_sw_min, off);
        uint32_t omax = __shfl_xor_sync(0xFFFFFFFFu, my_sw_max, off);
        if (omin < my_sw_min) my_sw_min = omin;
        if (omax > my_sw_max) my_sw_max = omax;
    }
    // Functions calling setjmp always have used_callee_mask == 0; requiring !has_call || used_callee_mask != 0 guarantees setjmp safety!
    if (has_call && fm.used_callee_mask == 0u) return;
    __syncwarp();

    // Exact raw-call range check: O(1) bitset on interior 32-op buckets + exact ops[] scan on boundary buckets
    auto range_has_raw_call = [&](uint32_t lo, uint32_t hi) -> bool {
        if (lo > hi || !has_call) return false;
        uint32_t b0 = lo >> 5, b1 = hi >> 5;
        if (b1 >= 2048u) b1 = 2047u;
        for (uint32_t b = b0 + 1u; b < b1; b++) {
            if (ws.call_bits[b >> 5] & (1u << (b & 31u))) return true;
        }
        if (b0 < 2048u && (ws.call_bits[b0 >> 5] & (1u << (b0 & 31u)))) {
            uint32_t e0 = (b0 << 5) + 31u;
            if (e0 > hi) e0 = hi;
            if (e0 >= n) e0 = n - 1u;
            for (uint32_t k = lo; k <= e0; k++) {
                if (ops[k].op == IR_CALL_SYM || ops[k].op == IR_CALL_R64) return true;
            }
        }
        if (b1 > b0 && b1 < 2048u && (ws.call_bits[b1 >> 5] & (1u << (b1 & 31u)))) {
            uint32_t s1 = b1 << 5;
            if (s1 < lo) s1 = lo;
            uint32_t e1 = hi < n ? hi : (n - 1u);
            for (uint32_t k = s1; k <= e1; k++) {
                if (ops[k].op == IR_CALL_SYM || ops[k].op == IR_CALL_R64) return true;
            }
        }
        return false;
    };

    // Propagate loop_call_bits across backward-branch loops that actually enclose a call (2 passes for nested loops)
    if (has_call) {
        for (int cpass = 0; cpass < 3; cpass++) {
            for (uint32_t i = lane; i < n; i += 32u) {
                const IrOp& o = ops[i];
                if ((o.op == IR_JMP || o.op == IR_JCC) && o.imm < (uint64_t)i) {
                    uint32_t lo = (uint32_t)o.imm;
                    uint32_t b0 = lo >> 5;
                    uint32_t b1 = i >> 5;
                    if (b1 >= 2048u) b1 = 2047u;
                    bool loop_has_call = (cpass == 0) ? range_has_raw_call(lo, i) : false;
                    if (!loop_has_call && cpass > 0) {
                        for (uint32_t b = b0; b <= b1; b++) {
                            if (ws.loop_call_bits[b >> 5] & (1u << (b & 31u))) { loop_has_call = true; break; }
                        }
                    }
                    if (loop_has_call) {
                        for (uint32_t b = b0; b <= b1; b++) atomicOr(&ws.loop_call_bits[b >> 5], 1u << (b & 31u));
                    }
                }
            }
            __syncwarp();
        }
    }

    auto ht_insert = [&](int32_t d) -> int {
        uint32_t h = ((uint32_t)(-d) * 2654435761u) >> 23; // 0..511
        for (uint32_t p = 0u; p < 512u; p++) {
            uint32_t s = (h + p) & 511u;
            int32_t cur = ws.ht_disp[s];
            if (cur == d) return (int)s;
            if (cur == 0) {
                int32_t prev = atomicCAS(&ws.ht_disp[s], 0, d);
                if (prev == 0 || prev == d) return (int)s;
            }
        }
        return -1;
    };

    // 2. Scan all [RBP, -d] accesses and deduplicated LEAs in parallel
    for (uint32_t i = lane; i < n; i += 32u) {
        const IrOp& o = ops[i];
        uint8_t op = o.op;
        if (op == IR_NOP) continue;
        bool r1_bp = ((o.r1 & 15u) == RBP);
        bool r2_bp = ((o.r2 & 15u) == RBP);
        if (!r1_bp && !r2_bp) continue;
        if (op == IR_PUSH || op == IR_POP || op == IR_LEAVE || op == IR_PROLOGUE_SUB_RSP ||
            op == IR_MOV_RR64 || op == IR_MOV_RR32 || op == IR_JMP || op == IR_JCC ||
            op == IR_SETCC || op == IR_CALL_SYM || op == IR_CALL_R64) continue;

        int32_t d = (int32_t)(int64_t)o.imm;
        if (op == IR_LEA && r2_bp) {
            if (d < 0) {
                int32_t sp = o.aux ? (int32_t)o.aux : 1024;
                int lslot = ht_insert(d);
                if (lslot >= 0) atomicMax(&ws.ht_lea_span[lslot], sp);
                else atomicOr(&ws.lea_ovf, 1u);
            }
            continue;
        }
        if (d >= 0) continue;

        uint8_t rk = 255u;
        if ((o.flags & 0x30u) == 0u) {
            if (op == IR_MOV_RM64 && r2_bp)        rk = 1u;
            else if (op == IR_MOV_MR64 && r1_bp)   rk = 15u; // write-only 64-bit: no RM64 upper-32 read
            else if (op == IR_MOVSXD_RM && r2_bp)  rk = 2u;
            else if (op == IR_MOV_RM32 && r2_bp)   rk = 3u;
            else if (op == IR_MOV_MR32 && r1_bp)   rk = 4u;
            else if (op == IR_MOVZX_RM8 && r2_bp)  rk = 5u;
            else if (op == IR_MOVSX_RM8 && r2_bp)  rk = 6u;
            else if (op == IR_MOV_MR8 && r1_bp)    rk = 7u;
            else if (op == IR_MOVZX_RM16 && r2_bp) rk = 8u;
            else if (op == IR_MOVSX_RM16 && r2_bp) rk = 9u;
            else if (op == IR_MOV_MR16 && r1_bp)   rk = 10u;
        }
        int slot = ht_insert(d);
        if (slot < 0) {
            if (rk == 255u) atomicOr(&ws.lea_ovf, 1u);
            continue;
        }
        atomicMin(&ws.ht_first[slot], i);
        atomicMax(&ws.ht_last[slot], i);
        uint32_t b = i >> 5;
        uint32_t w = (b < 2048u && (ws.loop_bits[b >> 5] & (1u << (b & 31u)))) ? 16u : 1u;
        uint32_t old = ws.ht_state[slot];
        while (true) {
            uint8_t ck = (uint8_t)(old >> 24);
            uint32_t cu = old & 0x00FFFFFFu;
            uint8_t nk = ck;
            auto is32k = [](uint8_t x) { return x == 2u || x == 3u || x == 4u || x == 12u; };
            auto is8k  = [](uint8_t x) { return x == 5u || x == 6u || x == 7u || x == 13u; };
            auto is16k = [](uint8_t x) { return x == 8u || x == 9u || x == 10u || x == 14u; };
            if (ck == 255u || rk == 255u) nk = 255u;
            else if (ck == 0u) nk = rk;
            else if (ck == 4u && (rk == 2u || rk == 3u)) nk = rk;
            else if (rk == 4u && (ck == 2u || ck == 3u)) nk = ck;
            else if (ck == 7u && (rk == 5u || rk == 6u)) nk = rk;
            else if (rk == 7u && (ck == 5u || ck == 6u)) nk = ck;
            else if (ck == 10u && (rk == 8u || rk == 9u)) nk = rk;
            else if (rk == 10u && (ck == 8u || ck == 9u)) nk = ck;
            else if (ck != rk) {
                if ((ck == 1u && rk == 15u) || (ck == 15u && rk == 1u)) nk = 1u; // pure 64-bit
                else if ((ck == 15u && is32k(rk)) || (rk == 15u && is32k(ck))) nk = 12u; // MR64 + 32-bit only (no RM64 -> no BFM!)
                else if (is32k(ck) && is32k(rk))      nk = 12u; // 32-bit mixed-sign (mov w, w!)
                else if (is8k(ck) && is8k(rk))   nk = 13u; // 8-bit mixed-sign (uxtb!)
                else if (is16k(ck) && is16k(rk)) nk = 14u; // 16-bit mixed-sign (uxth!)
                else                             nk = 11u; // Cross-width mixed slot (BFM!)
            }
            uint32_t nu = (nk == 255u) ? 0u : ((cu + w > 65000u) ? 65000u : (cu + w));
            uint32_t nv = ((uint32_t)nk << 24) | nu;
            if (nv == old) break;
            uint32_t prev = atomicCAS(&ws.ht_state[slot], old, nv);
            if (prev == old) break;
            old = prev;
        }
        // If SIMD/128-bit memory op touches [RBP, d..d+15], also poison d+8
        if (rk == 255u && (op == IR_VST128 || op == IR_VLD128)) {
            int s2 = ht_insert(d + 8);
            if (s2 >= 0) atomicOr(&ws.ht_state[s2], 255u << 24);
            else atomicOr(&ws.lea_ovf, 1u);
        }
    }
    __syncwarp();
    // Compact unique LEAs from ht_lea_span[512] into lea_disp[256]
    for (uint32_t s = lane; s < 512u; s += 32u) {
        if (ws.ht_lea_span[s] > 0 && ws.ht_disp[s] < 0) {
            uint32_t li = atomicAdd(&ws.n_leas, 1u);
            if (li < 256u) { ws.lea_disp[li] = ws.ht_disp[s]; ws.lea_span[li] = ws.ht_lea_span[s]; }
            else atomicOr(&ws.lea_ovf, 1u);
        }
    }
    __syncwarp();
    if (ws.lea_ovf != 0u) return;

    // 3. Reject slots overlapping any LEA or any other stack slot within 8 bytes (prevents partial struct/union aliasing!)
    uint32_t nleas = ws.n_leas;
    for (uint32_t s = lane; s < 512u; s += 32u) {
        int32_t cd = ws.ht_disp[s];
        if (cd < 0 && (ws.ht_state[s] >> 24) != 255u) {
            bool bad = false;
            for (uint32_t l = 0u; l < nleas; l++) {
                if (cd < ws.lea_disp[l] + ws.lea_span[l] && cd + 8 > ws.lea_disp[l]) { bad = true; break; }
            }
            if (!bad) {
                auto slot_w = [](uint8_t k) -> int32_t {
                    if (k == 2u || k == 3u || k == 4u) return 4;
                    if (k == 8u || k == 9u || k == 10u) return 2;
                    if (k == 5u || k == 6u || k == 7u) return 1;
                    return 8;
                };
                int32_t w1 = slot_w((uint8_t)(ws.ht_state[s] >> 24));
                for (uint32_t s2 = 0u; s2 < 512u; s2++) {
                    if (s2 == s) continue;
                    int32_t d2 = ws.ht_disp[s2];
                    if (d2 < 0) {
                        int32_t w2 = slot_w((uint8_t)(ws.ht_state[s2] >> 24));
                        if (cd < d2 + w2 && d2 < cd + w1) { bad = true; break; }
                    }
                }
            }
            if (bad) ws.ht_state[s] = (255u << 24);
        }
    }
    __syncwarp();

    // 4. Wave 16/19: In non-leaf functions, allocate zero-spill call-free locals to x12..x15 (+ x6, x7 when !has_arg67) FIRST
    // using exact boundary-bucket call range checking so locals dying before a call never spill callee-saved x24..x28!
    if (has_call) {
        static const uint8_t NONLEAF_CF[6] = {12, 13, 14, 15, 6, 7};
        int max_cf = has_arg67 ? 4 : 6;
        for (int r = 0; r < max_cf && out.n < 12; r++) {
            uint32_t best_u = 1u;
            int32_t  best_s = -1;
            for (uint32_t s = lane; s < 512u; s += 32u) {
                if (ws.ht_disp[s] < 0) {
                    uint32_t st = ws.ht_state[s];
                    uint8_t k = (uint8_t)(st >> 24);
                    uint32_t u = st & 0x00FFFFFFu;
                    if ((k == 1u || k == 2u || k == 3u || k == 5u || k == 6u || k == 8u || k == 9u || k == 11u || k == 12u || k == 13u || k == 14u) && u > best_u) {
                        uint32_t fi = ws.ht_first[s], li = ws.ht_last[s];
                        if (fi <= li && !range_has_raw_call(fi, li)) {
                            uint32_t b0 = fi >> 5, b1 = li >> 5;
                            if (b1 >= 2048u) b1 = 2047u;
                            bool cf_ok = true;
                            for (uint32_t b = b0; b <= b1; b++) {
                                if (ws.loop_call_bits[b >> 5] & (1u << (b & 31u))) { cf_ok = false; break; }
                            }
                            if (cf_ok && has_sw_jt && !(li < my_sw_min || fi > my_sw_max)) {
                                // Inside switch jump-table span: allow only strictly single-BB (no branch targets or SW_JT ops in [fi..li])
                                if (li - fi > 64u) {
                                    cf_ok = false;
                                } else {
                                    for (uint32_t kk = fi; kk <= li; kk++) {
                                        uint8_t kop = ops[kk].op;
                                        if (kop == IR_SW_JUMPTABLE || kop == IR_SW_JT_DEFAULT || kop == IR_SW_JT_ENTRY ||
                                            kop == IR_CLABEL || (kk > fi && (ops[kk].flags & 1u) != 0u)) {
                                            cf_ok = false; break;
                                        }
                                    }
                                }
                            }
                            if (cf_ok) {
                                best_u = u;
                                best_s = (int32_t)s;
                            }
                        }
                    }
                }
            }
            for (int off = 16; off > 0; off >>= 1) {
                uint32_t ou = __shfl_xor_sync(0xFFFFFFFFu, best_u, off);
                int32_t  os = __shfl_xor_sync(0xFFFFFFFFu, best_s, off);
                if (os >= 0 && (best_s < 0 || ou > best_u || (ou == best_u && os < best_s))) {
                    best_u = ou;
                    best_s = os;
                }
            }
            if (best_s < 0) break;
            out.disp[out.n]    = ws.ht_disp[best_s];
            out.kind[out.n]    = (uint8_t)(ws.ht_state[best_s] >> 24);
            out.a64_reg[out.n] = NONLEAF_CF[r];
            if (lane == 0u) ws.ht_state[best_s] = (254u << 24);
            __syncwarp();
            out.n++;
        }
    }

    // 5. Pick top hottest remaining eligible locals (Wave 10C: 12 regs in leaf w/o arg6/7 incl. x30 LR!, 10 w/ arg6/7, 5 callee-saved non-leaf)
    static const uint8_t LEAF_AVAIL12[12] = {12, 13, 14, 15, 30, 6, 7, 24, 25, 26, 27, 28};
    static const uint8_t LEAF_AVAIL10[10] = {12, 13, 14, 15, 30, 24, 25, 26, 27, 28};
    static const uint8_t NONLEAF_AVAIL[5] = {24, 25, 26, 27, 28};
    int max_ext = has_call ? 5 : (has_arg67 ? 10 : 12);
    const uint8_t* avail = has_call ? NONLEAF_AVAIL : (has_arg67 ? LEAF_AVAIL10 : LEAF_AVAIL12);

    for (int r = 0; r < max_ext && out.n < 12; r++) {
        // Callee-saved x24..x28 cost prologue/epilogue stp/ldp on every call: require >= 4 weighted uses!
        uint32_t best_u = (avail[r] >= 24u && avail[r] <= 28u) ? 3u : 1u;
        int32_t  best_s = -1;
        for (uint32_t s = lane; s < 512u; s += 32u) {
            if (ws.ht_disp[s] < 0) {
                uint32_t st = ws.ht_state[s];
                uint8_t k = (uint8_t)(st >> 24);
                uint32_t u = st & 0x00FFFFFFu;
                if ((k == 1u || k == 2u || k == 3u || k == 5u || k == 6u || k == 8u || k == 9u || k == 11u || k == 12u || k == 13u || k == 14u) && u > best_u) {
                    best_u = u;
                    best_s = (int32_t)s;
                }
            }
        }
        for (int off = 16; off > 0; off >>= 1) {
            uint32_t ou = __shfl_xor_sync(0xFFFFFFFFu, best_u, off);
            int32_t  os = __shfl_xor_sync(0xFFFFFFFFu, best_s, off);
            if (os >= 0 && (best_s < 0 || ou > best_u || (ou == best_u && os < best_s))) {
                best_u = ou;
                best_s = os;
            }
        }
        if (best_s < 0) break;
        out.disp[out.n]    = ws.ht_disp[best_s];
        out.kind[out.n]    = (uint8_t)(ws.ht_state[best_s] >> 24);
        out.a64_reg[out.n] = avail[r];
        if (avail[r] >= 24u && avail[r] <= 28u) out.n_cs++;
        if (lane == 0u) ws.ht_state[best_s] = (254u << 24);
        __syncwarp();
        out.n++;
    }

    if (out.n_cs > 0) {
        uint32_t orig_fsz = (uint32_t)((ops[2].imm + 15ULL) & ~15ULL);
        out.ext_save_base = -(int32_t)(orig_fsz + 8u);
        out.extra_fsz     = ((uint32_t)out.n_cs * 8u + 15u) & ~15u;
    }
}

__device__ inline void lower_arm64_warp(
    uint32_t jid,
    uint32_t lane,
    FuncJob* __restrict__ d_jobs,
    const IrOp* __restrict__ d_ir_arena,
    const IrFuncMeta* __restrict__ d_meta,
    uint32_t* __restrict__ d_ir_to_byte,
    uint8_t* __restrict__ d_code_arena,
    uint32_t* __restrict__ d_code_bump,
    uint32_t code_arena_cap,
    RelocRec* __restrict__ d_reloc_arena,
    uint32_t* __restrict__ d_reloc_bump,
    uint32_t reloc_arena_cap,
    A64ExtScratch& ext_ws)
{
    FuncJob& fj = d_jobs[jid];
    if (fj.func_flags & 512u) return;
    if (((fj.func_flags & 16u) && !(fj.func_flags & 1024u)) || (fj.func_flags & 64u)) {
        if (lane == 0u) { fj.code_len = 0; fj.reloc_count = 0; }
        return;
    }
    const IrFuncMeta fm = d_meta[jid];
    uint32_t n = fm.ir_len;
    const IrOp* ops = d_ir_arena + fm.ir_off;
    uint32_t* ir_pos = d_ir_to_byte + fm.ir_off;

    // AArch64-native extra register promotion (X14..X15 leaf + X24..X28 callee-saved, 8/16/32/64-bit!)
    A64ExtRegs ext;
    arm64_find_ext_regs(lane, ops, n, fm, ext_ws, ext);

    uint32_t c_s = 0u, c_e = 0u;
    if (n <= 512u) {
        if (lane == 0u) { c_s = 0u; c_e = n; }
    } else {
        uint32_t chunk = (n + 31u) >> 5;
        if (chunk < 128u) chunk = 128u;
        c_s = lane * chunk;
        if (c_s >= n) { c_s = n; c_e = n; }
        else          { c_e = (c_s + chunk < n) ? (c_s + chunk) : n; }
    }

    // Wave 13A: On AArch64 SP is always 16-byte aligned (prologues & PUSH/POP are 16-byte aligned),
    // so paired x86-64 dynamic call-alignment wrappers (MOV r,RSP; SUB RSP,16; AND RSP,-16; MOV [RSP],r ... MOV RSP,[RSP])
    // are pure no-ops! Symmetric forward/backward pairing guarantees prefix & restore are ALWAYS skipped together.
    auto is_align_wrap_start = [&](uint32_t k) -> bool {
        if (k + 3u >= n) return false;
        if (ops[k].op != IR_MOV_RR64 || (ops[k].r2 & 15u) != RSP) return false;
        uint8_t tmp = ops[k].r1 & 15u;
        if (tmp == RSP || tmp == RBP) return false;
        return ops[k + 1u].op == IR_SUB_RI64 && (ops[k + 1u].r1 & 15u) == RSP && ops[k + 1u].imm == 16ULL &&
               ops[k + 2u].op == IR_AND_RI64 && (ops[k + 2u].r1 & 15u) == RSP && ops[k + 2u].imm == 0xFFFFFFFFFFFFFFF0ULL &&
               ops[k + 3u].op == IR_MOV_MR64 && (ops[k + 3u].r1 & 15u) == RSP && (ops[k + 3u].r2 & 15u) == tmp && ops[k + 3u].imm == 0ULL &&
               (ops[k + 1u].flags & 1u) == 0u && (ops[k + 2u].flags & 1u) == 0u && (ops[k + 3u].flags & 1u) == 0u;
    };
    auto is_align_wrap_restore = [&](uint32_t idx) -> bool {
        return ops[idx].op == IR_MOV_RM64 && (ops[idx].r1 & 15u) == RSP && (ops[idx].r2 & 15u) == RSP && ops[idx].imm == 0ULL;
    };
    auto align_wrap_prefix_paired = [&](uint32_t k) -> bool {
        if (!is_align_wrap_start(k)) return false;
        uint32_t lim = (k + 68u < n) ? (k + 68u) : n;
        for (uint32_t m = k + 4u; m < lim; m++) {
            if ((ops[m].flags & 1u) != 0u) return false;
            if (is_align_wrap_restore(m)) return true;
            uint8_t mop = ops[m].op;
            if (mop == IR_JMP || mop == IR_JCC || mop == IR_RET || mop == IR_LEAVE ||
                mop == IR_PUSH || mop == IR_POP || mop == IR_UD2 ||
                mop == IR_INLINE_ASM || mop == IR_RAW_BYTES || is_align_wrap_start(m))
                return false;
        }
        return false;
    };
    auto align_wrap_restore_paired = [&](uint32_t idx) -> bool {
        if (!is_align_wrap_restore(idx)) return false;
        if ((ops[idx].flags & 1u) != 0u) return false;
        uint32_t lo = (idx > 68u) ? (idx - 68u) : 3u;
        for (int32_t m = (int32_t)idx - 1; m >= (int32_t)lo; m--) {
            if (m >= 3 && is_align_wrap_start((uint32_t)(m - 3))) {
                return ((uint32_t)m + 1u <= idx) && ((uint32_t)(idx - (uint32_t)(m - 3)) < 68u);
            }
            if ((ops[m].flags & 1u) != 0u) return false;
            uint8_t mop = ops[m].op;
            if (mop == IR_JMP || mop == IR_JCC || mop == IR_RET || mop == IR_LEAVE ||
                mop == IR_PUSH || mop == IR_POP || mop == IR_UD2 ||
                mop == IR_INLINE_ASM || mop == IR_RAW_BYTES || is_align_wrap_restore((uint32_t)m))
                return false;
        }
        return false;
    };
    auto is_align_wrap_op = [&](uint32_t idx) -> bool {
        if (align_wrap_restore_paired(idx)) return true;
        if (align_wrap_prefix_paired(idx)) return true;
        if (idx >= 1u && align_wrap_prefix_paired(idx - 1u)) return true;
        if (idx >= 2u && align_wrap_prefix_paired(idx - 2u)) return true;
        if (idx >= 3u && align_wrap_prefix_paired(idx - 3u)) return true;
        return false;
    };

    // Wave 13B: Recognize balanced same-BB `sub rsp, K ... add rsp, K` call-arg windows so sp_fsz
    // stays active everywhere outside those tiny call windows (eliminates hundreds of `sub x17, x29`!).
    auto is_balanced_sp_sub = [&](uint32_t idx) -> bool {
        if (ops[idx].op != IR_SUB_RI64 || (ops[idx].r1 & 15u) != RSP || ops[idx].imm == 0ULL) return false;
        uint64_t K = ops[idx].imm;
        uint32_t lim_sp = (idx + 64u < n) ? (idx + 64u) : n;
        for (uint32_t j = idx + 1u; j < lim_sp; j++) {
            if (is_align_wrap_op(j)) continue;
            if ((ops[j].flags & 1u) != 0u) return false;
            uint8_t jop = ops[j].op;
            if (jop == IR_NOP) continue;
            if (jop == IR_ADD_RI64 && (ops[j].r1 & 15u) == RSP && ops[j].imm == K) return true;
            if (jop == IR_JMP || jop == IR_JCC || jop == IR_RET || jop == IR_LEAVE ||
                jop == IR_PUSH || jop == IR_POP || jop == IR_INLINE_ASM || jop == IR_RAW_BYTES ||
                jop == IR_PROLOGUE_SUB_RSP) return false;
            if ((jop == IR_SUB_RR64 || jop == IR_ADD_RR64 || jop == IR_SUB_RI64 || jop == IR_ADD_RI64 ||
                 jop == IR_AND_RI64 || jop == IR_MOV_RR64 || jop == IR_MOV_RM64 || jop == IR_LEA) &&
                (ops[j].r1 & 15u) == RSP) return false;
        }
        return false;
    };
    auto is_balanced_sp_add = [&](uint32_t idx) -> bool {
        if (ops[idx].op != IR_ADD_RI64 || (ops[idx].r1 & 15u) != RSP || ops[idx].imm == 0ULL) return false;
        uint64_t K = ops[idx].imm;
        uint32_t lo_sp = (idx > 64u) ? (idx - 64u) : 3u;
        for (uint32_t j = idx; j > lo_sp; ) {
            if ((ops[j].flags & 1u) != 0u) return false;
            j--;
            if (is_align_wrap_op(j)) continue;
            uint8_t jop = ops[j].op;
            if (jop == IR_NOP) continue;
            if (jop == IR_SUB_RI64 && (ops[j].r1 & 15u) == RSP && ops[j].imm == K) return true;
            if (jop == IR_JMP || jop == IR_JCC || jop == IR_RET || jop == IR_LEAVE ||
                jop == IR_PUSH || jop == IR_POP || jop == IR_INLINE_ASM || jop == IR_RAW_BYTES ||
                jop == IR_PROLOGUE_SUB_RSP) return false;
            if ((jop == IR_SUB_RR64 || jop == IR_ADD_RR64 || jop == IR_SUB_RI64 || jop == IR_ADD_RI64 ||
                 jop == IR_AND_RI64 || jop == IR_MOV_RR64 || jop == IR_MOV_RM64 || jop == IR_LEA) &&
                (ops[j].r1 & 15u) == RSP) return false;
        }
        return false;
    };

    // Check if SP == FP - sp_fsz is invariant across the function body outside balanced call-arg windows
    uint32_t sp_fsz = 0u;
    if (n >= 3u && ops[0].op == IR_PUSH && (ops[0].r1 & 15u) == RBP &&
        ops[1].op == IR_MOV_RR64 && (ops[1].r1 & 15u) == RBP && (ops[1].r2 & 15u) == RSP &&
        ops[2].op == IR_PROLOGUE_SUB_RSP) {
        bool my_dirty = false;
        for (uint32_t i = 3u + lane; i < n; i += 32u) {
            if (is_align_wrap_op(i)) continue;
            if (is_balanced_sp_sub(i) || is_balanced_sp_add(i)) continue;
            uint8_t op = ops[i].op;
            if (op == IR_PUSH || op == IR_POP || op == IR_INLINE_ASM || op == IR_RAW_BYTES ||
                op == IR_PROLOGUE_SUB_RSP) {
                my_dirty = true; break;
            }
            if ((op == IR_SUB_RR64 || op == IR_ADD_RR64 || op == IR_SUB_RI64 || op == IR_ADD_RI64 ||
                 op == IR_AND_RI64 || op == IR_MOV_RR64 || op == IR_MOV_RM64 || op == IR_LEA) &&
                (ops[i].r1 & 15u) == RSP) {
                my_dirty = true; break;
            }
        }
        if (!__any_sync(0xFFFFFFFFu, my_dirty)) {
            sp_fsz = (uint32_t)((ops[2].imm + 15ULL) & ~15ULL) + ext.extra_fsz;
        }
    }

    // Compute whether chunk start c_s begins inside a balanced `sub rsp, K ... add rsp, K` window
    uint32_t init_sp_delta = 0u;
    if (sp_fsz > 0u && c_s > 3u) {
        uint32_t lo_sp = (c_s > 64u) ? (c_s - 64u) : 3u;
        for (uint32_t j = c_s; j > lo_sp; ) {
            if ((ops[j].flags & 1u) != 0u) break;
            j--;
            if (is_align_wrap_op(j)) continue;
            uint8_t jop = ops[j].op;
            if (jop == IR_NOP) continue;
            if (jop == IR_ADD_RI64 && (ops[j].r1 & 15u) == RSP) break;
            if (jop == IR_SUB_RI64 && (ops[j].r1 & 15u) == RSP && ops[j].imm > 0ULL) {
                init_sp_delta = (uint32_t)ops[j].imm;
                break;
            }
            if (jop == IR_JMP || jop == IR_JCC || jop == IR_RET || jop == IR_LEAVE) break;
        }
    }

    // Wave 31/32: 4-slot Lockstep Pass-1A/1B stack-slot store-to-reload cache
    // Supports both x86-64 GPR values and promoted AArch64 ext-reg values, disjoint stack slots,
    // and 2-op/3-op try_emit_ext_fuse_arm64 preservation!
    struct A64LastStk {
        int32_t disp[4];
        int32_t ext_off[4];
        uint8_t a64_reg[4];
        uint8_t x64_reg[4]; // 0..15 = x64 GPR, 0xFEu = ext reg (keyed by ext_off), 0xFFu = empty
        uint8_t is64[4];
        uint8_t rr;
        __device__ __forceinline__ void clear() {
            for (int k = 0; k < 4; k++) x64_reg[k] = 0xFFu;
            rr = 0u;
        }
        __device__ __forceinline__ void inv_x64(uint8_t r) {
            if (r == RBP) { clear(); return; }
            for (int k = 0; k < 4; k++) if (x64_reg[k] == r) x64_reg[k] = 0xFFu;
        }
        __device__ __forceinline__ void inv_ext(int32_t eoff) {
            for (int k = 0; k < 4; k++) if (x64_reg[k] == 0xFEu && ext_off[k] == eoff) x64_reg[k] = 0xFFu;
        }
        __device__ __forceinline__ void inv_disp_overlap(int32_t d, int32_t sz) {
            for (int k = 0; k < 4; k++) {
                if (x64_reg[k] != 0xFFu) {
                    int32_t ssz = is64[k] ? 8 : 4;
                    if (d < disp[k] + ssz && disp[k] < d + sz) x64_reg[k] = 0xFFu;
                }
            }
        }
        __device__ __forceinline__ void put(int32_t d, uint8_t a64r, uint8_t x64r, int32_t eoff, uint8_t i64) {
            inv_disp_overlap(d, i64 ? 8 : 4);
            int slot = -1;
            for (int k = 0; k < 4; k++) if (x64_reg[k] == 0xFFu) { slot = k; break; }
            if (slot < 0) { slot = (int)(rr & 3u); rr = (uint8_t)((rr + 1u) & 3u); }
            disp[slot] = d; a64_reg[slot] = a64r; x64_reg[slot] = x64r; ext_off[slot] = eoff; is64[slot] = i64;
        }
    };
    auto a64_try_fwd_last_stk = [&](uint32_t idx, A64LastStk& ls, Arm64Asm& out) -> bool {
        const IrOp& o = ops[idx];
        if ((o.flags & 0x30u) != 0u || (o.r2 & 15u) != RBP) return false;
        int32_t d = (int32_t)(int64_t)o.imm;
        if (d >= 0) return false;
        uint8_t op = o.op;
        if (op != IR_MOV_RM64 && op != IR_MOV_RM32 && op != IR_MOVSXD_RM) return false;
        int hit = -1;
        for (int k = 0; k < 4; k++) {
            if (ls.x64_reg[k] != 0xFFu && ls.disp[k] == d) { hit = k; break; }
        }
        if (hit < 0) return false;
        if (op == IR_MOV_RM64 && !ls.is64[hit]) return false;
        uint8_t dst = o.r1 & 15u;
        uint8_t xd = x64_to_a64_reg(dst), xs = ls.a64_reg[hit];
        if (xd == A64_SP || xs == A64_SP) return false;
        if (op == IR_MOV_RM64) {
            if (xd != xs) out.mov_rr(true, xd, xs);
            if (dst != ls.x64_reg[hit]) ls.inv_x64(dst);
        } else if (op == IR_MOV_RM32) {
            out.mov_rr(false, xd, xs);
            ls.inv_x64(dst);
        } else {
            out.sxtw64(xd, xs);
            ls.inv_x64(dst);
        }
        return true;
    };
    auto a64_update_last_stk_single = [&](uint32_t idx, A64LastStk& ls) {
        const IrOp& o = ops[idx];
        uint8_t op = o.op;
        if (op == IR_NOP) return;
        if ((op == IR_MOV_MR64 || op == IR_MOV_MR32) && (o.r1 & 15u) == RBP &&
            (int32_t)(int64_t)o.imm < 0 && (o.flags & 0x30u) == 0u) {
            int32_t d = (int32_t)(int64_t)o.imm;
            if (ext.find(d) >= 0) { ls.inv_ext(d); return; }
            uint8_t sr = o.r2 & 15u;
            uint8_t a64r = x64_to_a64_reg(sr);
            if (sr != RSP && sr != RBP && a64r != A64_SP) {
                ls.put(d, a64r, sr, 0, (op == IR_MOV_MR64) ? 1u : 0u);
            } else {
                ls.inv_disp_overlap(d, (op == IR_MOV_MR64) ? 8 : 4);
            }
            return;
        }
        if ((op == IR_MOV_RM64 || op == IR_MOV_RM32) && (o.r2 & 15u) == RBP &&
            (int32_t)(int64_t)o.imm < 0 && (o.flags & 0x30u) == 0u) {
            uint8_t dr = o.r1 & 15u;
            ls.inv_x64(dr);
            int32_t d = (int32_t)(int64_t)o.imm;
            if (ext.find(d) < 0) {
                uint8_t a64r = x64_to_a64_reg(dr);
                if (dr != RSP && dr != RBP && a64r != A64_SP) {
                    ls.put(d, a64r, dr, 0, (op == IR_MOV_RM64) ? 1u : 0u);
                }
            }
            return;
        }
        uint8_t r1 = o.r1 & 15u;
        if ((op == IR_MOV_MR16 || op == IR_MOV_MR8) && r1 == RBP &&
            (int32_t)(int64_t)o.imm < 0 && (o.flags & 0x30u) == 0u) {
            int32_t d = (int32_t)(int64_t)o.imm;
            if (ext.find(d) >= 0) { ls.inv_ext(d); return; }
            ls.inv_disp_overlap(d, (op == IR_MOV_MR16) ? 2 : 1);
            return;
        }
        if (op == IR_CMP_RR64 || op == IR_CMP_RR32 || op == IR_CMP_RI64 || op == IR_CMP_RI32 ||
            op == IR_TEST_RR64 || op == IR_TEST_RR32) {
            return;
        }
        if (op == IR_SETCC) {
            ls.inv_x64(o.r2 & 15u);
            return;
        }
        switch (op) {
            case IR_MOV_RI64: case IR_MOV_RI32: case IR_LEA_RIP_RELOC:
            case IR_MOV_RIP_GOT: case IR_MOV_SYM_32S:
            case IR_MOV_RR64: case IR_MOV_RR32: case IR_LEA:
            case IR_MOVSXD_RR: case IR_MOVSX_RR8: case IR_MOVZX_RR8:
            case IR_MOVSX_RR16: case IR_MOVZX_RR16:
            case IR_MOV_RM64: case IR_MOV_RM32: case IR_MOVSXD_RM:
            case IR_MOVSX_RM8: case IR_MOVZX_RM8: case IR_MOVSX_RM16: case IR_MOVZX_RM16:
            case IR_ADD_RR64: case IR_SUB_RR64: case IR_AND_RR64: case IR_OR_RR64: case IR_XOR_RR64:
            case IR_ADD_RR32: case IR_SUB_RR32: case IR_AND_RR32: case IR_OR_RR32: case IR_XOR_RR32:
            case IR_ADD_RI64: case IR_SUB_RI64: case IR_AND_RI64: case IR_OR_RI64: case IR_XOR_RI64:
            case IR_ADD_RI32: case IR_SUB_RI32: case IR_AND_RI32: case IR_OR_RI32: case IR_XOR_RI32:
            case IR_SHL_I64: case IR_SHR_I64: case IR_SAR_I64:
            case IR_SHL_CL64: case IR_SHR_CL64: case IR_SAR_CL64:
            case IR_SHL_CL32: case IR_SHR_CL32: case IR_SAR_CL32:
            case IR_IMUL_RR64: case IR_IMUL_RR32: case IR_IMUL_RRI64:
            case IR_BSWAP64: case IR_BSWAP32: case IR_BSR64: case IR_BSR32:
            case IR_BSF64: case IR_BSF32: case IR_POPCNT64: case IR_POPCNT32:
            case IR_NEG64: case IR_NEG32: case IR_NOT64: case IR_NOT32:
                ls.inv_x64(r1);
                return;
            default:
                ls.clear();
                return;
        }
    };
    auto a64_update_last_stk_ext_fuse = [&](uint32_t idx, uint32_t c_ext, A64LastStk& ls) {
        const IrOp& o0 = ops[idx];
        const IrOp& o1 = ops[idx + 1u];
        int32_t eoff0 = (int32_t)(int64_t)o0.imm;
        int ei0 = ((o0.r2 & 15u) == RBP && eoff0 < 0) ? ext.find(eoff0) : -1;
        if (c_ext == 2u && ei0 >= 0) {
            uint8_t tmp = o0.r1 & 15u;
            uint8_t op1 = o1.op;
            if (op1 == IR_CMP_RR64 || op1 == IR_CMP_RR32 || op1 == IR_CMP_RI64 || op1 == IR_CMP_RI32 ||
                op1 == IR_TEST_RR64 || op1 == IR_TEST_RR32) {
                return;
            }
            if ((op1 == IR_LEA || op1 == IR_MOV_RR64 || op1 == IR_MOV_RR32 ||
                 op1 == IR_MOV_RM64 || op1 == IR_MOV_RM32 || op1 == IR_MOVSXD_RM ||
                 op1 == IR_MOVZX_RM8 || op1 == IR_MOVSX_RM8 || op1 == IR_MOVZX_RM16 || op1 == IR_MOVSX_RM16) &&
                (o1.r2 & 15u) == tmp) {
                ls.inv_x64(o1.r1 & 15u);
                return;
            }
            if ((op1 == IR_MOV_MR64 || op1 == IR_MOV_MR32 || op1 == IR_MOV_MR16 || op1 == IR_MOV_MR8) &&
                (o1.r1 & 15u) == RBP && (int32_t)(int64_t)o1.imm < 0 && (o1.flags & 0x30u) == 0u) {
                int32_t d1 = (int32_t)(int64_t)o1.imm;
                if (ext.find(d1) >= 0) { ls.inv_ext(d1); return; }
                // Case 1l: ext_load tmp, xe; MOV_MR64/32 [RBP, d1], tmp -> record xe in stack cache!
                if ((op1 == IR_MOV_MR64 || op1 == IR_MOV_MR32) && (o1.r2 & 15u) == tmp) {
                    uint8_t k0 = ext.kind[ei0];
                    bool v64 = (o0.op == IR_MOV_RM64 && (k0 == 1u || k0 == 11u)) || (o0.op == IR_MOVSXD_RM && k0 == 2u);
                    bool v32 = (o0.op == IR_MOV_RM32 && (k0 == 3u || k0 == 4u || k0 == 11u || k0 == 12u)) ||
                               (o0.op == IR_MOVSXD_RM && (k0 == 2u || k0 == 11u || k0 == 12u));
                    if ((op1 == IR_MOV_MR64 && v64) || (op1 == IR_MOV_MR32 && (v64 || v32))) {
                        ls.put(d1, ext.a64_reg[ei0], 0xFEu, eoff0, (op1 == IR_MOV_MR64) ? 1u : 0u);
                        return;
                    }
                }
                ls.inv_disp_overlap(d1, (op1 == IR_MOV_MR64) ? 8 : ((op1 == IR_MOV_MR32) ? 4 : 2));
                return;
            }
            bool alu64 = false, alu_r2 = false, alu_cl = false;
            if (a64_is_alu3_op(op1, alu64, alu_r2, alu_cl)) {
                ls.inv_x64(o1.r1 & 15u);
                return;
            }
        } else if (c_ext == 3u && ei0 >= 0) {
            const IrOp& o2 = ops[idx + 2u];
            uint8_t op2 = o2.op;
            // 1j: ext_load tmp; ALU tmp; MOV_RR dst, tmp -> writes only o2.r1!
            // 1n-3op: ext_load tmp; LEA dst, [tmp+d1]; ADD/SUB/LEA dst, d2 -> writes only o2.r1!
            // 1g/1m: ext_load tmp; ADD/LEA ...; LOAD dst, [...] -> writes only o2.r1!
            if (op2 == IR_MOV_RR64 || op2 == IR_MOV_RR32 || op2 == IR_ADD_RI64 || op2 == IR_SUB_RI64 || op2 == IR_LEA ||
                op2 == IR_MOV_RM64 || op2 == IR_MOV_RM32 || op2 == IR_MOVSXD_RM ||
                op2 == IR_MOVZX_RM8 || op2 == IR_MOVSX_RM8 || op2 == IR_MOVZX_RM16 || op2 == IR_MOVSX_RM16) {
                ls.inv_x64(o2.r1 & 15u);
                return;
            }
            // 1i: ext_load tmp; ALU tmp; ext_store [RBP, ext2], tmp -> writes only ext2!
            if ((op2 == IR_MOV_MR64 || op2 == IR_MOV_MR32) && (o2.r1 & 15u) == RBP &&
                (int32_t)(int64_t)o2.imm < 0 && ext.find((int32_t)(int64_t)o2.imm) >= 0) {
                ls.inv_ext((int32_t)(int64_t)o2.imm);
                return;
            }
        }
        ls.clear();
    };

    // Pass 1A: Zero-write exact sizing (CSEL/CSINC/CSNEG/CSET, TBZ/CBZ, EXT-fuse, indexed/LEA/UBFX/MADD, 3-addr ALU, LDP/STP)
    Arm64Asm sizer{nullptr, 0, 0, nullptr, 0, 0, false};
    uint32_t sp_delta = init_sp_delta;
    A64DeferredExt def_ext{0xFFu, 0u, 0u, 0u, 0u, 0u};
    A64LastStk last_stk; last_stk.clear();
    for (uint32_t i = c_s; i < c_e; i++) {
        if ((ops[i].flags & 1u) != 0u) last_stk.clear();
        if (is_align_wrap_op(i)) { last_stk.clear(); continue; }
        uint32_t cur_sp_fsz = (sp_delta == 0u) ? sp_fsz : 0u;
        if (sp_fsz > 0u && ops[i].op == IR_SUB_RI64 && (ops[i].r1 & 15u) == RSP) sp_delta += (uint32_t)ops[i].imm;
        else if (sp_fsz > 0u && ops[i].op == IR_ADD_RI64 && (ops[i].r1 & 15u) == RSP) sp_delta -= (uint32_t)ops[i].imm;
        if (def_ext.tmp != 0xFFu && i <= def_ext.last_idx &&
            ((def_ext.use_mask & (uint16_t)(1u << (i - def_ext.start_idx))) != 0u)) {
            a64_try_emit_ext_use_arm64(i, n, ops, sizer, cur_sp_fsz, &ext, def_ext.tmp, def_ext.xe, def_ext.is64_val != 0u, false);
            if (i == def_ext.last_idx) {
                def_ext.tmp = 0xFFu;
                bool a64_u = false, r2_u = false, cl_u = false;
                if (i + 1u < c_e && a64_is_alu3_op(ops[i].op, a64_u, r2_u, cl_u) && !a64_u &&
                    ops[i + 1u].op == IR_MOV_RR32 && (ops[i + 1u].flags & 0x31u) == 0u &&
                    (ops[i + 1u].r1 & 15u) == (ops[i].r1 & 15u) && (ops[i + 1u].r2 & 15u) == (ops[i].r1 & 15u)) {
                    i++;
                }
            }
            last_stk.clear();
            continue;
        }
        if (def_ext.tmp != 0xFFu && i + 1u == def_ext.last_idx && i + 1u < c_e) {
            uint32_t c_dsh = a64_try_emit_def_ext_shift_alu(i, c_e, n, ops, sizer, &ext, def_ext.tmp, def_ext.xe, def_ext.is64_val != 0u);
            if (c_dsh > 0u) { def_ext.tmp = 0xFFu; last_stk.clear(); i += c_dsh - 1u; continue; }
        }
        uint32_t lim_e = def_ext.next_use(i, c_e);
        uint32_t c_csel = try_emit_csel_arm64(i, lim_e, n, ops, sizer, &ext);
        if (c_csel > 0u) { last_stk.clear(); i += c_csel - 1u; continue; }
        uint32_t c_ccmp = try_emit_ccmp_arm64(i, lim_e, n, ops, sizer);
        if (c_ccmp > 0u) { last_stk.clear(); i += c_ccmp - 1u; continue; }
        uint32_t c_tbz = try_emit_tbz_arm64(i, lim_e, n, ops, sizer, cur_sp_fsz, &ext);
        if (c_tbz > 0u) { last_stk.clear(); i += c_tbz - 1u; continue; }
        uint32_t c_scbz = try_emit_sxtw_cbz_arm64(i, lim_e, n, ops, sizer);
        if (c_scbz > 0u) { last_stk.clear(); i += c_scbz - 1u; continue; }
        if (ops[i].op == IR_TEST_RR64 || ops[i].op == IR_TEST_RR32 ||
            ops[i].op == IR_CMP_RI64 || ops[i].op == IR_CMP_RI32) {
            Arm64Asm probe{nullptr, 0, 0, nullptr, 0, 0, false};
            if (try_emit_csel_arm64(i + 1u, lim_e, n, ops, probe, &ext) == 0u &&
                try_emit_cbz_arm64(i, lim_e, n, ops, sizer)) {
                last_stk.clear(); i++; continue;
            }
        }
        uint32_t c_call = try_emit_call_fuse_arm64(i, lim_e, n, ops, sizer, cur_sp_fsz, &ext);
        if (c_call > 0u) { last_stk.clear(); i += c_call - 1u; continue; }
        uint32_t c_ext = try_emit_ext_fuse_arm64(i, lim_e, n, ops, sizer, cur_sp_fsz, &ext);
        if (c_ext > 0u) { a64_update_last_stk_ext_fuse(i, c_ext, last_stk); i += c_ext - 1u; continue; }
        if (a64_try_defer_ext_load(i, lim_e, n, ops, cur_sp_fsz, &ext, def_ext)) continue;
        if (a64_try_fwd_last_stk(i, last_stk, sizer)) continue;
        uint32_t c_idx = try_emit_indexed_arm64(i, lim_e, n, ops, sizer, cur_sp_fsz, &ext);
        if (c_idx > 0u) { last_stk.clear(); i += c_idx - 1u; continue; }
        uint32_t c_alu = try_emit_3addr_arm64(i, lim_e, n, ops, sizer, cur_sp_fsz, &ext);
        if (c_alu > 0u) { bool had_st = false; for (uint32_t k = 0u; k < c_alu; k++) { uint8_t kop = ops[i + k].op; if (kop == IR_MOV_MR64 || kop == IR_MOV_MR32 || kop == IR_MOV_MR16 || kop == IR_MOV_MR8) had_st = true; else last_stk.inv_x64(ops[i + k].r1 & 15u); } if (had_st) last_stk.clear(); i += c_alu - 1u; continue; }
        if (try_emit_pair_arm64(i, lim_e, ops, sizer, &ext)) {
            if ((ops[i].r1 & 15u) != (ops[i + 1u].r1 & 15u)) {
                a64_update_last_stk_single(i, last_stk);
                a64_update_last_stk_single(i + 1u, last_stk);
            } else { last_stk.clear(); }
            i++; continue;
        }
        emit_one_ir_op_arm64(i, ops, n, fm, sizer, cur_sp_fsz, &ext);
        a64_update_last_stk_single(i, last_stk);
    }
    uint32_t my_cb = sizer.pos;
    uint32_t my_rc = sizer.num_relocs;

    uint32_t inc_cb = my_cb, inc_rc = my_rc;
    for (int off = 1; off < 32; off <<= 1) {
        uint32_t ncb = __shfl_up_sync(0xFFFFFFFFu, inc_cb, off);
        uint32_t nrc = __shfl_up_sync(0xFFFFFFFFu, inc_rc, off);
        if (lane >= (uint32_t)off) { inc_cb += ncb; inc_rc += nrc; }
    }
    uint32_t my_code_off = inc_cb - my_cb;
    uint32_t my_rel_off  = inc_rc - my_rc;
    uint32_t tot_code    = __shfl_sync(0xFFFFFFFFu, inc_cb, 31);
    uint32_t tot_rel     = __shfl_sync(0xFFFFFFFFu, inc_rc, 31);

    uint32_t code_off = 0u, rel_off = 0u;
    if (lane == 0u) {
        code_off = atomicAdd(d_code_bump, (tot_code + 15u) & ~15u);
        rel_off  = atomicAdd(d_reloc_bump, tot_rel);
    }
    code_off = __shfl_sync(0xFFFFFFFFu, code_off, 0);
    rel_off  = __shfl_sync(0xFFFFFFFFu, rel_off, 0);
    if (code_off + tot_code > code_arena_cap || rel_off + tot_rel > reloc_arena_cap) {
        if (lane == 0u) fj.error_code = -99;
        return;
    }

    // Pass 1B: Parallel emit into disjoint slices (identical order to Pass 1A!)
    Arm64Asm a{d_code_arena + code_off, my_code_off, tot_code, d_reloc_arena + rel_off, my_rel_off, tot_rel, false};
    sp_delta = init_sp_delta;
    def_ext = {0xFFu, 0u, 0u, 0u, 0u, 0u};
    last_stk.clear();
    for (uint32_t i = c_s; i < c_e; i++) {
        uint32_t start_pos = a.pos;
        ir_pos[i] = start_pos;
        if ((ops[i].flags & 1u) != 0u) last_stk.clear();
        if (is_align_wrap_op(i)) { last_stk.clear(); continue; }
        uint32_t cur_sp_fsz = (sp_delta == 0u) ? sp_fsz : 0u;
        if (sp_fsz > 0u && ops[i].op == IR_SUB_RI64 && (ops[i].r1 & 15u) == RSP) sp_delta += (uint32_t)ops[i].imm;
        else if (sp_fsz > 0u && ops[i].op == IR_ADD_RI64 && (ops[i].r1 & 15u) == RSP) sp_delta -= (uint32_t)ops[i].imm;
        if (def_ext.tmp != 0xFFu && i <= def_ext.last_idx &&
            ((def_ext.use_mask & (uint16_t)(1u << (i - def_ext.start_idx))) != 0u)) {
            a64_try_emit_ext_use_arm64(i, n, ops, a, cur_sp_fsz, &ext, def_ext.tmp, def_ext.xe, def_ext.is64_val != 0u, false);
            if (i == def_ext.last_idx) {
                def_ext.tmp = 0xFFu;
                bool a64_u = false, r2_u = false, cl_u = false;
                if (i + 1u < c_e && a64_is_alu3_op(ops[i].op, a64_u, r2_u, cl_u) && !a64_u &&
                    ops[i + 1u].op == IR_MOV_RR32 && (ops[i + 1u].flags & 0x31u) == 0u &&
                    (ops[i + 1u].r1 & 15u) == (ops[i].r1 & 15u) && (ops[i + 1u].r2 & 15u) == (ops[i].r1 & 15u)) {
                    ir_pos[i + 1u] = a.pos;
                    i++;
                }
            }
            last_stk.clear();
            continue;
        }
        if (def_ext.tmp != 0xFFu && i + 1u == def_ext.last_idx && i + 1u < c_e) {
            uint32_t c_dsh = a64_try_emit_def_ext_shift_alu(i, c_e, n, ops, a, &ext, def_ext.tmp, def_ext.xe, def_ext.is64_val != 0u);
            if (c_dsh > 0u) {
                def_ext.tmp = 0xFFu;
                last_stk.clear();
                for (uint32_t k = 1u; k < c_dsh; k++) ir_pos[i + k] = a.pos;
                i += c_dsh - 1u;
                continue;
            }
        }
        uint32_t lim_e = def_ext.next_use(i, c_e);
        uint32_t c_csel = try_emit_csel_arm64(i, lim_e, n, ops, a, &ext);
        if (c_csel > 0u) {
            last_stk.clear();
            for (uint32_t k = 0u; k < c_csel; k++) ir_pos[i + k] = start_pos | 0x80000000u;
            i += c_csel - 1u;
            continue;
        }
        uint32_t c_ccmp = try_emit_ccmp_arm64(i, lim_e, n, ops, a);
        if (c_ccmp > 0u) {
            last_stk.clear();
            ir_pos[i] = start_pos | 0x80000000u;
            for (uint32_t k = 1u; k + 1u < c_ccmp; k++) {
                ir_pos[i + k] = (start_pos + ((k - 1u) >> 1) * 4u) | ((k & 1u) ? 0u : 0x80000000u);
            }
            ir_pos[i + c_ccmp - 1u] = a.pos - 4u;
            i += c_ccmp - 1u;
            continue;
        }
        uint32_t c_tbz = try_emit_tbz_arm64(i, lim_e, n, ops, a, cur_sp_fsz, &ext);
        if (c_tbz > 0u) {
            last_stk.clear();
            ir_pos[i + 1u] = (a.pos > start_pos + 4u) ? (a.pos - 4u) : a.pos;
            ir_pos[i + 2u] = (a.pos - 4u) | 0x40000000u;
            i += c_tbz - 1u;
            continue;
        }
        uint32_t c_scbz = try_emit_sxtw_cbz_arm64(i, lim_e, n, ops, a);
        if (c_scbz > 0u) {
            last_stk.clear();
            ir_pos[i + 1u] = a.pos;
            ir_pos[i + 2u] = start_pos | 0x40000000u;
            i += c_scbz - 1u;
            continue;
        }
        if (ops[i].op == IR_TEST_RR64 || ops[i].op == IR_TEST_RR32 ||
            ops[i].op == IR_CMP_RI64 || ops[i].op == IR_CMP_RI32) {
            Arm64Asm probe{nullptr, 0, 0, nullptr, 0, 0, false};
            if (try_emit_csel_arm64(i + 1u, lim_e, n, ops, probe, &ext) == 0u &&
                try_emit_cbz_arm64(i, lim_e, n, ops, a)) {
                last_stk.clear();
                ir_pos[i + 1u] = start_pos | 0x40000000u;
                i++;
                continue;
            }
        }
        uint32_t c_call = try_emit_call_fuse_arm64(i, lim_e, n, ops, a, cur_sp_fsz, &ext);
        if (c_call > 0u) {
            last_stk.clear();
            if (c_call >= 3u && ops[i + c_call - 1u].op == IR_JCC) {
                for (uint32_t k = 1u; k + 1u < c_call; k++) ir_pos[i + k] = a.pos - 4u;
                ir_pos[i + c_call - 1u] = (a.pos - 4u) | 0x40000000u;
            } else {
                for (uint32_t k = 1u; k < c_call; k++) ir_pos[i + k] = a.pos;
            }
            i += c_call - 1u;
            continue;
        }
        uint32_t c_ext = try_emit_ext_fuse_arm64(i, lim_e, n, ops, a, cur_sp_fsz, &ext);
        if (c_ext > 0u) {
            a64_update_last_stk_ext_fuse(i, c_ext, last_stk);
            if (c_ext == 3u && ops[i + 2u].op == IR_JCC) {
                ir_pos[i + 1u] = a.pos;
                ir_pos[i + 2u] = start_pos | 0x40000000u;
            } else {
                for (uint32_t k = 1u; k < c_ext; k++) ir_pos[i + k] = a.pos;
            }
            i += c_ext - 1u;
            continue;
        }
        if (a64_try_defer_ext_load(i, lim_e, n, ops, cur_sp_fsz, &ext, def_ext)) continue;
        if (a64_try_fwd_last_stk(i, last_stk, a)) continue;
        uint32_t c_idx = try_emit_indexed_arm64(i, lim_e, n, ops, a, cur_sp_fsz, &ext);
        if (c_idx > 0u) {
            last_stk.clear();
            for (uint32_t k = 1u; k < c_idx; k++) ir_pos[i + k] = a.pos;
            i += c_idx - 1u;
            continue;
        }
        uint32_t c_alu = try_emit_3addr_arm64(i, lim_e, n, ops, a, cur_sp_fsz, &ext);
        if (c_alu > 0u) {
            bool had_st = false; for (uint32_t k = 0u; k < c_alu; k++) { uint8_t kop = ops[i + k].op; if (kop == IR_MOV_MR64 || kop == IR_MOV_MR32 || kop == IR_MOV_MR16 || kop == IR_MOV_MR8) had_st = true; else last_stk.inv_x64(ops[i + k].r1 & 15u); } if (had_st) last_stk.clear();
            for (uint32_t k = 1u; k < c_alu; k++) ir_pos[i + k] = a.pos;
            i += c_alu - 1u;
            continue;
        }
        if (try_emit_pair_arm64(i, lim_e, ops, a, &ext)) {
            if ((ops[i].r1 & 15u) != (ops[i + 1u].r1 & 15u)) {
                a64_update_last_stk_single(i, last_stk);
                a64_update_last_stk_single(i + 1u, last_stk);
            } else { last_stk.clear(); }
            ir_pos[i + 1u] = a.pos;
            i++;
            continue;
        }
        emit_one_ir_op_arm64(i, ops, n, fm, a, cur_sp_fsz, &ext);
        a64_update_last_stk_single(i, last_stk);
    }
    __syncwarp();

    // Pass 2: Parallel B / B.cond / CBZ / CBNZ branch patching
    Arm64Asm pa{d_code_arena + code_off, tot_code, tot_code, nullptr, 0, 0, false};
    for (uint32_t i = lane; i < n; i += 32u) {
        uint8_t op = ops[i].op;
        if (op == IR_JMP) {
            uint32_t p = ir_pos[i];
            if (p & 0x80000000u) continue; // fused into CSEL/CSNEG
            uint32_t tgt_ir = (uint32_t)ops[i].imm;
            uint32_t tgt_byte = (tgt_ir < n) ? (ir_pos[tgt_ir] & 0x3FFFFFFFu) : tot_code;
            pa.patch_b(p & 0x3FFFFFFFu, tgt_byte);
        } else if (op == IR_JCC) {
            uint32_t p = ir_pos[i];
            if (p & 0x80000000u) continue; // fused into CSEL/CSNEG
            uint32_t tgt_ir = (uint32_t)ops[i].imm;
            uint32_t tgt_byte = (tgt_ir < n) ? (ir_pos[tgt_ir] & 0x3FFFFFFFu) : tot_code;
            if (p & 0x40000000u) {
                pa.patch_cbz_cbnz(p & 0x3FFFFFFFu, tgt_byte);
            } else {
                pa.patch_b_cond(p & 0x3FFFFFFFu, x64_cc_to_a64(ops[i].r1), tgt_byte);
            }
        } else if (op == IR_SW_JT_DEFAULT) {
            uint32_t p = ir_pos[i] & 0x3FFFFFFFu;
            uint32_t tgt_ir = (uint32_t)ops[i].imm;
            uint32_t tgt_byte = (tgt_ir < n) ? (ir_pos[tgt_ir] & 0x3FFFFFFFu) : tot_code;
            pa.patch_b_cond(p, x64_cc_to_a64(CC_AE), tgt_byte);
        } else if (op == IR_SW_JT_ENTRY) {
            uint32_t p = ir_pos[i] & 0x3FFFFFFFu;
            uint32_t tb_byte = ir_pos[i - ops[i].aux] & 0x3FFFFFFFu;
            uint32_t tgt_ir = (uint32_t)ops[i].imm;
            uint32_t tgt_byte = (tgt_ir < n) ? (ir_pos[tgt_ir] & 0x3FFFFFFFu) : tot_code;
            pa.patch32(p, (uint32_t)((int32_t)tgt_byte - (int32_t)tb_byte));
        }
    }
    __syncwarp();

    if (lane == 0u) {
        fj.code_off    = code_off;
        fj.code_len    = tot_code;
        fj.reloc_off   = rel_off;
        fj.reloc_count = tot_rel;
        fj.error_code  = 0;
    }
}

__global__ void k_arch_d_lower_arm64(
    FuncJob* __restrict__ d_jobs,
    const uint32_t* __restrict__ d_sorted_job_idx,
    uint32_t num_jobs,
    uint32_t* __restrict__ d_next_job,
    const IrOp* __restrict__ d_ir_arena,
    const IrFuncMeta* __restrict__ d_meta,
    uint32_t* __restrict__ d_ir_to_byte,
    uint8_t* __restrict__ d_code_arena,
    uint32_t* __restrict__ d_code_bump,
    uint32_t code_arena_cap,
    RelocRec* __restrict__ d_reloc_arena,
    uint32_t* __restrict__ d_reloc_bump,
    uint32_t reloc_arena_cap)
{
    __shared__ A64ExtScratch s_ext[2];
    uint32_t lane = threadIdx.x & 31u;
    uint32_t warp_id = threadIdx.x >> 5;
    while (true) {
        uint32_t slot = 0u;
        if (lane == 0u) slot = atomicAdd(d_next_job, 1u);
        slot = __shfl_sync(0xFFFFFFFFu, slot, 0);
        if (slot >= num_jobs) break;
        uint32_t jid = d_sorted_job_idx ? d_sorted_job_idx[slot] : slot;
        lower_arm64_warp(jid, lane, d_jobs, d_ir_arena, d_meta, d_ir_to_byte,
                         d_code_arena, d_code_bump, code_arena_cap,
                         d_reloc_arena, d_reloc_bump, reloc_arena_cap,
                         s_ext[warp_id]);
    }
}

void gpu_launch_lower_arm64(
    uint32_t warp_blocks,
    FuncJob* d_jobs,
    const uint32_t* d_sorted_job_idx,
    uint32_t num_jobs,
    uint32_t* d_next_job,
    const IrOp* d_ir_arena,
    const IrFuncMeta* d_meta,
    uint32_t* d_ir_to_byte,
    uint8_t* d_code_arena,
    uint32_t* d_code_bump,
    uint32_t code_arena_cap,
    RelocRec* d_reloc_arena,
    uint32_t* d_reloc_bump,
    uint32_t reloc_arena_cap)
{
    k_arch_d_lower_arm64<<<warp_blocks * 2u, 64>>>(
        d_jobs, d_sorted_job_idx, num_jobs, d_next_job, d_ir_arena, d_meta, d_ir_to_byte,
        d_code_arena, d_code_bump, code_arena_cap,
        d_reloc_arena, d_reloc_bump, reloc_arena_cap);
}
