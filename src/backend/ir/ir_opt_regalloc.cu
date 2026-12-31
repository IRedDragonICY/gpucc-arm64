#include "backend/ir/ir_passes.hpp"
#include "core/dev_utils.cuh"
#include <mutex>

namespace {

struct OptWarpSmem {
    int32_t  ht_disp[256];     // 0 = empty, <0 = negative rbp disp
    uint32_t ht_state[256];    // top 8 bits = kind (0/1/2/3/4/5/6/255), low 24 bits = uses
    int32_t  ht_lea_span[256]; // >0 = max LEA span seen at this disp
    uint32_t ht_span[256];     // max byte access width (1/2/4/8) seen at this disp
    uint32_t loop_arr[512];    // -O1: [0..63] loop bitmask; -O2+: [0..511] atomic loop nesting depth
    int32_t  lea_disp[128];
    int32_t  lea_span[128];
    uint32_t n_leas;
    uint32_t lea_ovf;
    uint32_t ht_count;
    uint32_t ht_ovf;
};

// Exact x86-64 / SSE2 register & EFLAGS use-def table covering all 147 opcodes in ir_op.hpp.
// Used at -O2+ for exact free-register discovery and dead-register/flag peephole proofs.
__device__ inline void regalloc_op_effects(
    const IrOp& o,
    uint16_t& gp_use,
    uint16_t& gp_def,
    uint16_t& xmm_use,
    uint16_t& xmm_def,
    bool& writes_flags,
    bool& reads_flags)
{
    gp_use = 0u; gp_def = 0u;
    xmm_use = 0u; xmm_def = 0u;
    writes_flags = false;
    reads_flags  = false;

    auto gbit = [](uint8_t r) -> uint16_t { return (r < 16u) ? (uint16_t)(1u << r) : 0u; };
    auto xbit = [](uint8_t r) -> uint16_t { return (r < 16u) ? (uint16_t)(1u << r) : 0u; };

    switch (o.op) {
        case IR_NOP:
        case IR_ASM_BARRIER:
        case IR_CLABEL:
        case IR_MFENCE:
        case IR_UD2:
        case IR_JMP:
            break;
        case IR_RET:
            gp_use = gbit(RAX) | gbit(RDX) | gbit(RSP);
            xmm_use = xbit(XMM0) | xbit(XMM1);
            break;
        case IR_LEAVE:
            gp_use = gbit(RBP) | gbit(RAX) | gbit(RDX);
            gp_def = gbit(RSP) | gbit(RBP);
            xmm_use = xbit(XMM0) | xbit(XMM1);
            break;
        case IR_PROLOGUE_SUB_RSP:
            gp_use = gbit(RSP) | gbit(RBP);
            gp_def = gbit(RSP) | ((o.r2 != 0u || o.aux > 16u) ? gbit(R11) : 0u);
            writes_flags = (o.imm != 0ULL || o.aux > 16u);
            break;
        case IR_PUSH:
            gp_use = gbit(o.r1) | gbit(RSP);
            gp_def = gbit(RSP);
            break;
        case IR_POP:
            gp_use = gbit(RSP);
            gp_def = gbit(o.r1) | gbit(RSP);
            break;
        case IR_MOV_RR64:
        case IR_MOV_RR32:
        case IR_MOVSX_RR8:
        case IR_MOVZX_RR8:
        case IR_MOVSX_RR16:
        case IR_MOVZX_RR16:
        case IR_MOVSXD_RR:
            gp_use = gbit(o.r2);
            gp_def = gbit(o.r1);
            break;
        case IR_MOV_RI64:
        case IR_MOV_RI32:
            gp_def = gbit(o.r1);
            writes_flags = (o.imm == 0ULL); // lowered as `xor r32, r32` when imm == 0
            break;
        case IR_MOV_RM64:
        case IR_MOV_RM32:
        case IR_MOVSXD_RM:
        case IR_MOVSX_RM8:
        case IR_MOVZX_RM8:
        case IR_MOVSX_RM16:
        case IR_MOVZX_RM16:
            gp_use = gbit(o.r2);
            gp_def = gbit(o.r1);
            break;
        case IR_MOV_MR64:
        case IR_MOV_MR32:
        case IR_MOV_MR16:
        case IR_MOV_MR8:
            gp_use = gbit(o.r1) | gbit(o.r2);
            break;
        case IR_LEA:
            if (o.r2 == 255u) {
                gp_def = gbit(o.r1);
            } else {
                gp_use = gbit(o.r2);
                gp_def = gbit(o.r1);
            }
            break;
        case IR_LEA_RIP_RELOC:
        case IR_MOV_RIP_GOT:
        case IR_MOV_SYM_32S:
            gp_def = gbit(o.r1);
            break;
        case IR_ADD_RR64: case IR_SUB_RR64: case IR_AND_RR64: case IR_OR_RR64: case IR_IMUL_RR64:
        case IR_ADD_RR32: case IR_SUB_RR32: case IR_AND_RR32: case IR_OR_RR32: case IR_IMUL_RR32:
            gp_use = gbit(o.r1) | gbit(o.r2);
            gp_def = gbit(o.r1);
            writes_flags = true;
            break;
        case IR_XOR_RR64:
        case IR_XOR_RR32:
            gp_use = (o.r1 == o.r2) ? 0u : (uint16_t)(gbit(o.r1) | gbit(o.r2));
            gp_def = gbit(o.r1);
            writes_flags = true;
            break;
        case IR_CMP_RR64: case IR_TEST_RR64:
        case IR_CMP_RR32: case IR_TEST_RR32:
            gp_use = gbit(o.r1) | gbit(o.r2);
            writes_flags = true;
            break;
        case IR_ADD_RI64: case IR_OR_RI64: case IR_AND_RI64: case IR_SUB_RI64: case IR_XOR_RI64:
        case IR_ADD_RI32: case IR_OR_RI32: case IR_AND_RI32: case IR_SUB_RI32: case IR_XOR_RI32:
            gp_use = gbit(o.r1);
            gp_def = gbit(o.r1);
            writes_flags = true;
            break;
        case IR_CMP_RI64:
        case IR_CMP_RI32:
            gp_use = gbit(o.r1);
            writes_flags = true;
            break;
        case IR_IMUL_RRI64:
        case IR_IMUL_RRI32:
            gp_use = gbit(o.r2);
            gp_def = gbit(o.r1);
            writes_flags = true;
            break;
        case IR_CQO:
        case IR_CDQ:
            gp_use = gbit(RAX);
            gp_def = gbit(RDX);
            break;
        case IR_IDIV64: case IR_DIV64:
        case IR_IDIV32: case IR_DIV32:
            gp_use = gbit(RAX) | gbit(RDX) | gbit(o.r1);
            gp_def = gbit(RAX) | gbit(RDX);
            writes_flags = true;
            break;
        case IR_MUL64:
        case IR_IMUL64:
            gp_use = gbit(RAX) | gbit(o.r1);
            gp_def = gbit(RAX) | gbit(RDX);
            writes_flags = true;
            break;
        case IR_NEG64: case IR_NEG32:
            gp_use = gbit(o.r1);
            gp_def = gbit(o.r1);
            writes_flags = true;
            break;
        case IR_NOT64: case IR_NOT32:
        case IR_BSWAP32: case IR_BSWAP64:
            gp_use = gbit(o.r1);
            gp_def = gbit(o.r1);
            break;
        case IR_SHL_CL64: case IR_SHR_CL64: case IR_SAR_CL64:
        case IR_SHL_CL32: case IR_SHR_CL32: case IR_SAR_CL32:
        case IR_ROL_CL64: case IR_ROR_CL64: case IR_ROL_CL32: case IR_ROR_CL32:
            gp_use = gbit(o.r1) | gbit(RCX);
            gp_def = gbit(o.r1);
            writes_flags = true;
            break;
        case IR_SHL_I64: case IR_SHR_I64: case IR_SAR_I64:
        case IR_SHL_I32: case IR_SHR_I32: case IR_SAR_I32:
        case IR_ROL_I64: case IR_ROR_I64: case IR_ROL_I32: case IR_ROR_I32:
            gp_use = gbit(o.r1);
            gp_def = gbit(o.r1);
            writes_flags = true;
            break;
        case IR_CMOVCC64:
        case IR_CMOVCC32:
            gp_use = gbit(o.r1) | gbit(o.r2);
            gp_def = gbit(o.r1);
            reads_flags = true;
            break;
        case IR_LEA_SIB:
            gp_use = ((o.r2 < 16u) ? gbit(o.r2) : 0u) | gbit((uint8_t)(o.aux & 0xFFu));
            gp_def = gbit(o.r1);
            break;
        case IR_SETCC:
            gp_def = gbit(o.r2);
            reads_flags = true;
            break;
        case IR_JCC:
            reads_flags = true;
            break;
        case IR_CALL_SYM:
            gp_use = gbit(RAX) | gbit(RDI) | gbit(RSI) | gbit(RDX) | gbit(RCX) | gbit(R8) | gbit(R9) | gbit(RSP);
            gp_def = gbit(RAX) | gbit(RCX) | gbit(RDX) | gbit(RSI) | gbit(RDI) | gbit(R8) | gbit(R9) | gbit(R10) | gbit(R11);
            xmm_use = 0x00FFu;
            xmm_def = 0xFFFFu;
            writes_flags = true;
            break;
        case IR_CALL_R64:
            if (o.r2 == 1u) {
                gp_use = 0xFFFFu;
                xmm_use = 0xFFFFu;
                reads_flags = true;
            } else {
                gp_use = gbit(o.r1) | gbit(RAX) | gbit(RDI) | gbit(RSI) | gbit(RDX) | gbit(RCX) | gbit(R8) | gbit(R9) | gbit(RSP);
                gp_def = gbit(RAX) | gbit(RCX) | gbit(RDX) | gbit(RSI) | gbit(RDI) | gbit(R8) | gbit(R9) | gbit(R10) | gbit(R11);
                xmm_use = 0x00FFu;
                xmm_def = 0xFFFFu;
                writes_flags = true;
            }
            break;
        case IR_REP_MOVSB:
            gp_use = gbit(RDI) | gbit(RSI) | gbit(RCX);
            gp_def = gbit(RDI) | gbit(RSI) | gbit(RCX);
            break;
        case IR_REP_STOSB:
            gp_use = gbit(RAX) | gbit(RDI) | gbit(RCX);
            gp_def = gbit(RDI) | gbit(RCX);
            break;
        case IR_BSR32: case IR_BSR64: case IR_BSF32: case IR_BSF64:
            gp_use = gbit(o.r1) | gbit(o.r2);
            gp_def = gbit(o.r1);
            writes_flags = true;
            break;
        case IR_POPCNT32: case IR_POPCNT64:
            gp_use = gbit(o.r2);
            gp_def = gbit(o.r1);
            writes_flags = true;
            break;
        case IR_MOVSD_RR: case IR_MOVSS_RR:
        case IR_CVTSS2SD: case IR_CVTSD2SS:
            xmm_use = xbit(o.r2);
            xmm_def = xbit(o.r1);
            break;
        case IR_MOVSD_XM: case IR_MOVSS_XM:
            gp_use = gbit(o.r2);
            xmm_def = xbit(o.r1);
            break;
        case IR_MOVSD_MX: case IR_MOVSS_MX:
            gp_use = gbit(o.r1);
            xmm_use = xbit(o.r2);
            break;
        case IR_MOVQ_XR: case IR_MOVD_XR:
        case IR_CVTSI2SD64: case IR_CVTSI2SS64:
            gp_use = gbit(o.r2);
            xmm_def = xbit(o.r1);
            break;
        case IR_MOVQ_RX: case IR_MOVD_RX:
        case IR_CVTTSD2SI64: case IR_CVTTSS2SI64:
            xmm_use = xbit(o.r2);
            gp_def = gbit(o.r1);
            break;
        case IR_ADDSD: case IR_SUBSD: case IR_MULSD: case IR_DIVSD:
        case IR_ADDSS: case IR_SUBSS: case IR_MULSS: case IR_DIVSS:
            xmm_use = xbit(o.r1) | xbit(o.r2);
            xmm_def = xbit(o.r1);
            break;
        case IR_UCOMISD: case IR_UCOMISS:
            xmm_use = xbit(o.r1) | xbit(o.r2);
            writes_flags = true;
            break;
        case IR_PXOR_XX:
            xmm_use = (o.r1 == o.r2) ? 0u : (uint16_t)(xbit(o.r1) | xbit(o.r2));
            xmm_def = xbit(o.r1);
            break;
        case IR_XCHG_MR:
        case IR_LOCK_XADD_MR:
            gp_use = gbit(o.r1) | gbit(o.r2);
            gp_def = gbit(o.r1);
            writes_flags = (o.op == IR_LOCK_XADD_MR);
            break;
        case IR_LOCK_CMPXCHG_MR:
            gp_use = gbit(RAX) | gbit(o.r1) | gbit(o.r2);
            gp_def = gbit(RAX);
            writes_flags = true;
            break;
        case IR_LEA_TLS:
            gp_def = gbit(RAX) | gbit(o.r1);
            writes_flags = true;
            break;
        default:
            gp_use = 0xFFFFu;
            gp_def = 0xFFFFu;
            xmm_use = 0xFFFFu;
            xmm_def = 0xFFFFu;
            reads_flags = true;
            writes_flags = true;
            break;
    }
}

__device__ __forceinline__ bool is_ctrl_flow_op(uint8_t op) {
    return op == IR_JMP || op == IR_JCC || op == IR_RET || op == IR_LEAVE ||
           op == IR_UD2 || op == IR_CALL_SYM || op == IR_CALL_R64 ||
           op == IR_INLINE_ASM || op == IR_RAW_BYTES || op == IR_ASM_BARRIER;
}

__device__ __forceinline__ bool is_gp_zext32_producer(const IrOp& o, uint8_t& out_dst) {
    switch (o.op) {
        case IR_MOV_RR32: case IR_MOV_RI32: case IR_MOV_RM32:
        case IR_MOVZX_RM8: case IR_MOVZX_RM16: case IR_MOVZX_RR8: case IR_MOVZX_RR16:
        case IR_ADD_RR32: case IR_SUB_RR32: case IR_AND_RR32: case IR_OR_RR32: case IR_XOR_RR32:
        case IR_ADD_RI32: case IR_SUB_RI32: case IR_AND_RI32: case IR_OR_RI32: case IR_XOR_RI32:
        case IR_IMUL_RR32: case IR_IMUL_RRI32:
        case IR_NEG32: case IR_NOT32: case IR_BSWAP32:
        case IR_SHL_CL32: case IR_SHR_CL32: case IR_SAR_CL32:
        case IR_SHL_I32:  case IR_SHR_I32:  case IR_SAR_I32:
        case IR_ROL_I32:  case IR_ROR_I32:  case IR_ROL_CL32: case IR_ROR_CL32:
        case IR_POPCNT32: case IR_MOVD_RX:
            out_dst = o.r1;
            return true;
        default:
            return false;
    }
}

__device__ __forceinline__ bool is_comm_gp64(uint8_t op) {
    return op == IR_ADD_RR64 || op == IR_AND_RR64 || op == IR_OR_RR64 ||
           op == IR_XOR_RR64 || op == IR_IMUL_RR64;
}

__device__ __forceinline__ bool is_comm_gp32(uint8_t op) {
    return op == IR_ADD_RR32 || op == IR_AND_RR32 || op == IR_OR_RR32 ||
           op == IR_XOR_RR32 || op == IR_IMUL_RR32;
}

__device__ __forceinline__ bool is_unary_imm_gp64(const IrOp& o) {
    switch (o.op) {
        case IR_ADD_RI64: case IR_SUB_RI64: case IR_AND_RI64: case IR_OR_RI64: case IR_XOR_RI64:
        case IR_SHL_I64:  case IR_SHR_I64:  case IR_SAR_I64:  case IR_ROL_I64: case IR_ROR_I64:
        case IR_NEG64:    case IR_NOT64:    case IR_BSWAP64:
            return o.r1 == RAX;
        case IR_IMUL_RRI64:
            return o.r1 == RAX && o.r2 == RAX;
        default:
            return false;
    }
}

__device__ __forceinline__ bool is_unary_imm_gp32(const IrOp& o) {
    switch (o.op) {
        case IR_ADD_RI32: case IR_SUB_RI32: case IR_AND_RI32: case IR_OR_RI32: case IR_XOR_RI32:
        case IR_SHL_I32:  case IR_SHR_I32:  case IR_SAR_I32:  case IR_ROL_I32: case IR_ROR_I32:
        case IR_NEG32:    case IR_NOT32:    case IR_BSWAP32:
            return o.r1 == RAX;
        case IR_IMUL_RRI32:
            return o.r1 == RAX && o.r2 == RAX;
        default:
            return false;
    }
}

__device__ __forceinline__ bool is_sd_binop(uint8_t op) {
    return op == IR_ADDSD || op == IR_SUBSD || op == IR_MULSD || op == IR_DIVSD;
}

__device__ __forceinline__ bool is_ss_binop(uint8_t op) {
    return op == IR_ADDSS || op == IR_SUBSS || op == IR_MULSS || op == IR_DIVSS;
}

__device__ __forceinline__ bool is_fp_comm(uint8_t op) {
    return op == IR_ADDSD || op == IR_MULSD || op == IR_ADDSS || op == IR_MULSS;
}

__device__ inline void opt_regalloc_warp(
    uint32_t jid,
    uint32_t lane,
    OptWarpSmem& ws,
    const FuncJob* __restrict__ d_jobs,
    const TuEnv* __restrict__ d_envs,
    const char* __restrict__ d_src,
    IrOp* __restrict__ d_ir_arena,
    IrFuncMeta* __restrict__ d_meta,
    OptTraceRec* __restrict__ d_opt_tr = nullptr)
{
    (void)d_src;
    if (d_jobs[jid].func_flags & 512u) return; // FJ_ICF_DUP: canonical representative optimizes shared IR
    uint64_t t_all = (d_opt_tr && lane == 0) ? clock64() : 0ULL;
    IrFuncMeta& fm = d_meta[jid];
    uint32_t n = fm.ir_len;
    IrOp* ops = d_ir_arena + fm.ir_off;
    const TuEnv& env = d_envs[d_jobs[jid].tu_id];

    // True -O0 unoptimized baseline: preserve only segment prefix bits required by x86 lowering,
    // skip all peephole fusion and callee-saved register promotion!
    if (cf_is_opt_o0(env.compile_flags)) {
        for (uint32_t i = lane; i < n; i += 32u) {
            ops[i].flags &= 0x30u;
        }
        if (lane == 0u) {
            fm.used_callee_mask = 0u;
            fm.callee_save_base = 0;
        }
        return;
    }
    if (n < 4) return;

    const bool is_o2 = (cf_opt_level(env.compile_flags) >= 2u);
    const uint32_t lshift = (n <= 4096u) ? 3u : ((n <= 16384u) ? 5u : 6u);

    uint64_t t_s0 = (d_opt_tr && lane == 0) ? clock64() : 0ULL;
    if (is_o2) {
        for (uint32_t s = lane; s < 512u; s += 32u) ws.loop_arr[s] = 0u;
    } else {
        ws.loop_arr[lane]      = 0u;
        ws.loop_arr[lane + 32] = 0u;
    }
    for (uint32_t s = lane; s < 256u; s += 32u) {
        ws.ht_disp[s]     = 0;
        ws.ht_state[s]    = 0u;
        ws.ht_lea_span[s] = 0;
        ws.ht_span[s]     = 0u;
    }
    if (lane == 0) { ws.n_leas = 0u; ws.lea_ovf = 0u; ws.ht_count = 0u; ws.ht_ovf = 0u; }

    // Step 0a (32-lane coalesced): clear flags, detect inline-asm/barrier, setjmp, and call-free status
    constexpr uint64_t H_SETJMP    = fnv1a_cstr("setjmp");
    constexpr uint64_t H__SETJMP   = fnv1a_cstr("_setjmp");
    constexpr uint64_t H_SIGSETJMP = fnv1a_cstr("__sigsetjmp");
    uint32_t my_asm = 0u, my_sj = 0u, my_call = 0u;
    uint32_t nsyms = env.num_syms;
    for (uint32_t i = lane; i < n; i += 32u) {
        uint8_t op = ops[i].op;
        ops[i].flags &= 0x30u; // preserve segment prefix bits (4..5)
        if (op == IR_INLINE_ASM || op == IR_ASM_BARRIER || op == IR_RAW_BYTES) {
            my_asm = 1u;
            my_call = 1u;
        } else if (op == IR_LEA_TLS) {
            my_call = 1u;
        } else if ((op == IR_LEA && ops[i].r2 == 255u) || (op == IR_CALL_R64 && ops[i].r2 == 1u)) {
            my_sj = 1u;
            my_call = 1u;
        } else if (op == IR_CALL_R64) {
            my_call = 1u;
        } else if (op == IR_CALL_SYM) {
            my_call = 1u;
            uint32_t sid = (uint32_t)ops[i].imm;
            if (sid < nsyms) {
                uint64_t nh = env.syms[sid].name_hash;
                if (nh == H_SETJMP || nh == H__SETJMP || nh == H_SIGSETJMP) my_sj = 1u;
            }
        }
    }
    bool has_asm         = (__any_sync(0xFFFFFFFFu, my_asm) != 0);
    bool has_setjmp      = (__any_sync(0xFFFFFFFFu, my_sj) != 0);
    bool has_call_or_asm = (__any_sync(0xFFFFFFFFu, my_call) != 0);
    __syncwarp();

    // Step 0b (32-lane coalesced): mark branch targets (bit 0) & loop-bucket bitmask / nesting depth in SMEM
    for (uint32_t i = lane; i < n; i += 32u) {
        uint8_t op = ops[i].op;
        if (op == IR_JMP || op == IR_JCC) {
            uint32_t tgt = (uint32_t)ops[i].imm;
            if (tgt < n) ops[tgt].flags |= 1u;
            if (!has_asm && !has_setjmp && tgt < i) {
                if (is_o2) {
                    if (i - tgt <= 4096u) {
                        uint32_t b0 = tgt >> lshift;
                        uint32_t b1 = i >> lshift;
                        if (b0 < 512u) {
                            if (b1 >= 512u) b1 = 511u;
                            for (uint32_t b = b0; b <= b1; b++) {
                                atomicAdd(&ws.loop_arr[b], 1u);
                            }
                        }
                    }
                } else if (i - tgt <= 2048u) {
                    uint32_t b0 = tgt >> 6;
                    uint32_t b1 = i >> 6;
                    if (b1 >= 2048u) b1 = 2047u;
                    for (uint32_t b = b0; b <= b1; b++) {
                        atomicOr(&ws.loop_arr[b >> 5], 1u << (b & 31u));
                    }
                }
            }
        } else if (op == IR_LEA && ops[i].r2 == 255u) {
            uint32_t tgt = (uint32_t)ops[i].imm;
            if (tgt < n) ops[tgt].flags |= 1u;
        }
    }
    __syncwarp();
    if (has_asm) return;

    auto is_tgt_c = [&](uint32_t idx) -> bool { return (ops[idx].flags & 1u) != 0; };
    uint64_t t_s1 = (d_opt_tr && lane == 0) ? clock64() : 0ULL;

    // Step 1 (32-lane L1-tiled chunk-parallel): Peephole Push/Pop & Assignment Fusion + Compare-Branch Fusion
    uint32_t tile_stride = (n < 256u) ? n : (32u * 256u);
    uint32_t lane_chunk  = (n < 256u) ? n : 256u;
    for (uint32_t tbase = 0; tbase < n; tbase += tile_stride) {
        uint32_t c_s = (n < 256u) ? (lane == 0u ? 0u : n) : (tbase + lane * lane_chunk);
        uint32_t c_e = (c_s + lane_chunk < n) ? (c_s + lane_chunk) : n;
        for (uint32_t i = c_s; i < c_e; i++) {
            uint8_t op = ops[i].op;
            if ((ops[i].flags & 0x30u) != 0) continue;
            if (op != IR_PUSH && op != IR_LEA && op != IR_ADD_RI64 && op != IR_SUB_RI64 && op != IR_MOV_RR64 &&
                op != IR_CMP_RR64 && op != IR_CMP_RR32 && op != IR_CMP_RI64 && op != IR_CMP_RI32) continue;

            // 1A: Eliminate ADD_RI64 r, 0 / SUB_RI64 r, 0 / MOV_RR r, r
            if ((op == IR_ADD_RI64 || op == IR_SUB_RI64) && ops[i].imm == 0) {
                ops[i].op = IR_NOP; continue;
            }
            if (op == IR_MOV_RR64 && ops[i].r1 == ops[i].r2) {
                ops[i].op = IR_NOP; continue;
            }

            // 1B: Direct Local Assignment Fusion
            if (op == IR_LEA && ops[i].r1 == RAX && ops[i].r2 == RBP && i + 4 < c_e &&
                !is_tgt_c(i+1) && !is_tgt_c(i+2) && !is_tgt_c(i+3) && !is_tgt_c(i+4) &&
                ops[i+1].op == IR_PUSH && ops[i+1].r1 == RAX &&
                ops[i+3].op == IR_POP  && ops[i+3].r1 == RCX &&
                (ops[i+4].op == IR_MOV_MR64 || ops[i+4].op == IR_MOV_MR32 || ops[i+4].op == IR_MOV_MR16 || ops[i+4].op == IR_MOV_MR8) &&
                (ops[i+4].flags & 0x30u) == 0 &&
                ops[i+4].r1 == RCX && ops[i+4].r2 == RAX && ops[i+4].imm == 0)
            {
                uint8_t mid = ops[i+2].op;
                bool safe_mid = (mid == IR_MOV_RI64 || mid == IR_MOV_RI32 || mid == IR_MOV_RM64 ||
                                 mid == IR_MOV_RM32 || mid == IR_MOVSXD_RM || mid == IR_MOVZX_RM8 ||
                                 mid == IR_MOVSX_RM8 || mid == IR_MOVZX_RM16 || mid == IR_MOVSX_RM16 ||
                                 mid == IR_LEA || mid == IR_LEA_RIP_RELOC || mid == IR_MOV_RIP_GOT || mid == IR_MOV_SYM_32S);
                if (safe_mid && ops[i+2].r1 == RAX) {
                    uint64_t disp = ops[i].imm;
                    ops[i].op = IR_NOP;
                    ops[i+1].op = IR_NOP;
                    ops[i+3].op = IR_NOP;
                    ops[i+4].r1 = RBP;
                    ops[i+4].imm = disp;
                    continue;
                }
            }

            // 1C: Binary Push/Pop Elimination + Immediate-RHS ALU Fusion
            if (op == IR_PUSH && ops[i].r1 == RAX && i + 3 < c_e &&
                !is_tgt_c(i+1) && !is_tgt_c(i+2) && !is_tgt_c(i+3) &&
                ops[i+2].op == IR_POP && ops[i+2].r1 == RCX)
            {
                uint8_t m = ops[i+1].op;
                bool simple_load = (m == IR_MOV_RI64 || m == IR_MOV_RI32 ||
                                    ((m == IR_MOV_RM64 || m == IR_MOV_RM32 || m == IR_MOVSXD_RM ||
                                      m == IR_MOVSX_RM8 || m == IR_MOVZX_RM8 || m == IR_MOVSX_RM16 || m == IR_MOVZX_RM16) &&
                                     ops[i+1].r2 == RBP && (ops[i+1].flags & 0x30u) == 0));
                uint8_t alu = ops[i+3].op;
                if (simple_load && ops[i+1].r1 == RAX) {
                    uint8_t fl3 = ops[i+3].flags;
                    ops[i] = {IR_MOV_RR64, RCX, RAX, ops[i].flags, 0, 0};
                    ops[i+2].op = IR_NOP;
                    if ((m == IR_MOV_RI64 || m == IR_MOV_RI32) &&
                        (int64_t)ops[i+1].imm >= -2147483648LL && (int64_t)ops[i+1].imm <= 2147483647LL) {
                        uint64_t imm = ops[i+1].imm;
                        if (alu == IR_CMP_RR64 && ops[i+3].r1 == RCX && ops[i+3].r2 == RAX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3] = {IR_CMP_RI64, RAX, 0, fl3, 0, imm};
                        } else if (alu == IR_CMP_RR32 && ops[i+3].r1 == RCX && ops[i+3].r2 == RAX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3] = {IR_CMP_RI32, RAX, 0, fl3, 0, imm};
                        } else if (alu == IR_ADD_RR64 && ops[i+3].r1 == RAX && ops[i+3].r2 == RCX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3] = {IR_ADD_RI64, RAX, 0, fl3, 0, imm};
                        } else if (alu == IR_AND_RR64 && ops[i+3].r1 == RAX && ops[i+3].r2 == RCX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3] = {IR_AND_RI64, RAX, 0, fl3, 0, imm};
                        } else if (alu == IR_OR_RR64 && ops[i+3].r1 == RAX && ops[i+3].r2 == RCX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3] = {IR_OR_RI64, RAX, 0, fl3, 0, imm};
                        } else if (alu == IR_XOR_RR64 && ops[i+3].r1 == RAX && ops[i+3].r2 == RCX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3] = {IR_XOR_RI64, RAX, 0, fl3, 0, imm};
                        } else if (alu == IR_IMUL_RR64 && ops[i+3].r1 == RAX && ops[i+3].r2 == RCX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3] = {IR_IMUL_RRI64, RAX, RAX, fl3, 0, imm};
                        } else if (alu == IR_SUB_RR64 && ops[i+3].r1 == RCX && ops[i+3].r2 == RAX &&
                                   i + 4 < c_e && !is_tgt_c(i+4) && ops[i+4].op == IR_MOV_RR64 &&
                                   ops[i+4].r1 == RAX && ops[i+4].r2 == RCX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP; ops[i+4].op = IR_NOP;
                            ops[i+3] = {IR_SUB_RI64, RAX, 0, fl3, 0, imm};
                        } else if (alu == IR_ADD_RR32 && ops[i+3].r1 == RAX && ops[i+3].r2 == RCX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3] = {IR_ADD_RI32, RAX, 0, fl3, 0, imm};
                        } else if (alu == IR_AND_RR32 && ops[i+3].r1 == RAX && ops[i+3].r2 == RCX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3] = {IR_AND_RI32, RAX, 0, fl3, 0, imm};
                        } else if (alu == IR_OR_RR32 && ops[i+3].r1 == RAX && ops[i+3].r2 == RCX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3] = {IR_OR_RI32, RAX, 0, fl3, 0, imm};
                        } else if (alu == IR_XOR_RR32 && ops[i+3].r1 == RAX && ops[i+3].r2 == RCX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3] = {IR_XOR_RI32, RAX, 0, fl3, 0, imm};
                        } else if (alu == IR_SUB_RR32 && ops[i+3].r1 == RCX && ops[i+3].r2 == RAX &&
                                   i + 4 < c_e && !is_tgt_c(i+4) && ops[i+4].op == IR_MOV_RR32 &&
                                   ops[i+4].r1 == RAX && ops[i+4].r2 == RCX) {
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP; ops[i+4].op = IR_NOP;
                            ops[i+3] = {IR_SUB_RI32, RAX, 0, fl3, 0, imm};
                        } else if (imm < 64 && alu == IR_MOV_RR64 && ops[i+3].r1 == RDX && ops[i+3].r2 == RAX &&
                                   i + 6 < c_e && !is_tgt_c(i+4) && !is_tgt_c(i+5) && !is_tgt_c(i+6) &&
                                   ops[i+4].op == IR_MOV_RR64 && ops[i+4].r1 == RAX && ops[i+4].r2 == RCX &&
                                   ops[i+5].op == IR_MOV_RR64 && ops[i+5].r1 == RCX && ops[i+5].r2 == RDX &&
                                   (ops[i+6].op == IR_SHL_CL64 || ops[i+6].op == IR_SHR_CL64 || ops[i+6].op == IR_SAR_CL64) &&
                                   ops[i+6].r1 == RAX) {
                            uint8_t sh_op = (ops[i+6].op == IR_SHL_CL64) ? IR_SHL_I64 :
                                            (ops[i+6].op == IR_SHR_CL64) ? IR_SHR_I64 : IR_SAR_I64;
                            uint8_t fl6 = ops[i+6].flags;
                            ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                            ops[i+3].op = IR_NOP; ops[i+4].op = IR_NOP; ops[i+5].op = IR_NOP;
                            ops[i+6] = {sh_op, RAX, (uint8_t)imm, fl6, 0, 0};
                        }
                    }
                    continue;
                }
            }

            // 1D: Compare + SetCC + Test + JCC Branch Fusion (4 ops -> 2 ops)
            if ((op == IR_CMP_RR64 || op == IR_CMP_RR32 || op == IR_CMP_RI64 || op == IR_CMP_RI32) &&
                i + 3 < c_e && !is_tgt_c(i+1) && !is_tgt_c(i+2) && !is_tgt_c(i+3) &&
                ops[i+1].op == IR_SETCC && ops[i+1].r2 == RAX &&
                ops[i+2].op == IR_TEST_RR64 && ops[i+2].r1 == RAX && ops[i+2].r2 == RAX &&
                ops[i+3].op == IR_JCC && (ops[i+3].r1 == CC_E || ops[i+3].r1 == CC_NE))
            {
                uint8_t cc = ops[i+1].r1;
                if (ops[i+3].r1 == CC_E) cc ^= 1;
                ops[i].flags |= 4u;
                ops[i+1].op = IR_NOP;
                ops[i+2].op = IR_NOP;
                ops[i+3].r1 = cc;
                continue;
            }
        }
    }
    __syncwarp();
    if (has_setjmp) return;

    uint64_t t_s2cand = (d_opt_tr && lane == 0) ? clock64() : 0ULL;

    // Step 2A (32-lane coalesced + O(1) bounded-probe SMEM hash table): Collect candidates & stack LEAs
    // Strictly atomic accesses on shared hash table entries to guarantee 0 racecheck hazards!
    auto ht_find_or_add = [&](int32_t d) -> int {
        uint32_t h = (((uint32_t)(-d) >> 2) * 2654435761u) & 255u;
        for (uint32_t step = 0; step < 16u; step++) {
            uint32_t p = (h + step) & 255u;
            int32_t prev = atomicCAS(&ws.ht_disp[p], 0, d);
            if (prev == 0) { atomicAdd(&ws.ht_count, 1u); return (int)p; }
            if (prev == d) return (int)p;
        }
        return -1;
    };

    static const uint32_t W_TBL[7] = {1u, 16u, 128u, 1024u, 4096u, 16384u, 65536u};
    const uint32_t u_cap = is_o2 ? 0x00F00000u : 65000u;

    for (uint32_t i = lane; i < n; i += 32u) {
        IrOp o = ops[i];
        uint8_t op = o.op;
        if (op == IR_NOP || (o.flags & 0x30u) != 0) continue;
        int32_t d = (int32_t)(int64_t)o.imm;
        if (d >= 0) continue;
        uint8_t req_k = 0;
        int32_t lea_sp = 0;
        uint32_t acc_span = 0u;
        if (op == IR_LEA && o.r2 == RBP) {
            req_k = 255;
            lea_sp = o.aux ? (int32_t)o.aux : 1024;
        } else if (op == IR_MOV_RM64 && o.r2 == RBP) { req_k = 1; acc_span = 8u; }
        else if (op == IR_MOV_MR64 && o.r1 == RBP)   { req_k = 1; acc_span = 8u; }
        else if (op == IR_MOVSXD_RM && o.r2 == RBP)  { req_k = 2; acc_span = 4u; }
        else if (op == IR_MOV_RM32 && o.r2 == RBP)   { req_k = 3; acc_span = 4u; }
        else if (op == IR_MOV_MR32 && o.r1 == RBP)   { req_k = 4; acc_span = 4u; }
        else if ((op == IR_MOVSX_RM8 || op == IR_MOVZX_RM8) && o.r2 == RBP)   { req_k = 255; acc_span = 1u; }
        else if ((op == IR_MOVSX_RM16 || op == IR_MOVZX_RM16) && o.r2 == RBP) { req_k = 255; acc_span = 2u; }
        else if (op == IR_MOVSD_XM && o.r2 == RBP)   { req_k = is_o2 ? 5 : 255; acc_span = 8u; }
        else if (op == IR_MOVSS_XM && o.r2 == RBP)   { req_k = is_o2 ? 6 : 255; acc_span = 4u; }
        else if (op == IR_MOV_MR8 && o.r1 == RBP)    { req_k = 255; acc_span = 1u; }
        else if (op == IR_MOV_MR16 && o.r1 == RBP)   { req_k = 255; acc_span = 2u; }
        else if (op == IR_MOVSD_MX && o.r1 == RBP)   { req_k = is_o2 ? 5 : 255; acc_span = 8u; }
        else if (op == IR_MOVSS_MX && o.r1 == RBP)   { req_k = is_o2 ? 6 : 255; acc_span = 4u; }
        else if ((op == IR_XCHG_MR || op == IR_LOCK_XADD_MR || op == IR_LOCK_CMPXCHG_MR) && o.r2 == RBP) {
            req_k = 255;
            acc_span = o.aux ? (uint32_t)o.aux : 8u;
        }
        else continue;

        int slot = ht_find_or_add(d);
        if (lea_sp > 0) {
            if (slot >= 0) {
                atomicMax(&ws.ht_lea_span[slot], lea_sp);
                atomicOr(&ws.ht_state[slot], 255u << 24);
            } else {
                atomicOr(&ws.lea_ovf, 1u);
            }
            continue;
        }
        if (slot < 0) {
            atomicOr(&ws.ht_ovf, 1u);
            continue;
        }
        atomicMax(&ws.ht_span[slot], acc_span);
        uint32_t w;
        if (is_o2) {
            uint32_t b = i >> lshift;
            uint32_t ld = (b < 512u) ? ws.loop_arr[b] : 0u;
            if (ld > 6u) ld = 6u;
            w = W_TBL[ld];
        } else {
            uint32_t b = i >> 6;
            w = (b < 2048u && (ws.loop_arr[b >> 5] & (1u << (b & 31u)))) ? 8u : 1u;
        }
        uint32_t old = atomicOr(&ws.ht_state[slot], 0u);
        while (true) {
            uint8_t cur_k = (uint8_t)(old >> 24);
            uint32_t cur_u = old & 0x00FFFFFFu;
            uint8_t new_k = cur_k;
            if (cur_k == 255u || req_k == 255u) new_k = 255u;
            else if (cur_k == 0u) new_k = req_k;
            else if (cur_k == 4u && (req_k == 2u || req_k == 3u)) new_k = req_k;
            else if (req_k == 4u && (cur_k == 2u || cur_k == 3u)) new_k = cur_k;
            else if (cur_k != req_k) new_k = 255u;
            uint32_t new_u = (new_k == 255u) ? 0u : ((cur_u + w > u_cap) ? u_cap : (cur_u + w));
            uint32_t nv = ((uint32_t)new_k << 24) | new_u;
            if (nv == old) break;
            uint32_t prev = atomicCAS(&ws.ht_state[slot], old, nv);
            if (prev == old) break;
            old = prev;
        }
    }
    __syncwarp();
    if (ws.ht_ovf != 0u) return;

    uint64_t t_s2lea = (d_opt_tr && lane == 0) ? clock64() : 0ULL;
    // Step 2B (32-lane parallel): Compact unique deduplicated LEAs from ht_lea_span[256] & check overlap
    if (ws.lea_ovf == 0u) {
        for (uint32_t s = lane; s < 256u; s += 32u) {
            int32_t sp = ws.ht_lea_span[s];
            if (sp > 0) {
                uint32_t li = atomicAdd(&ws.n_leas, 1u);
                if (li < 128u) {
                    ws.lea_disp[li] = ws.ht_disp[s];
                    ws.lea_span[li] = sp;
                } else {
                    atomicOr(&ws.lea_ovf, 1u);
                }
            }
        }
        __syncwarp();
        if (ws.lea_ovf == 0u) {
            uint32_t nleas = ws.n_leas;
            if (nleas > 0u) {
                for (uint32_t s = lane; s < 256u; s += 32u) {
                    int32_t cd = ws.ht_disp[s];
                    if (cd < 0 && (ws.ht_state[s] >> 24) != 255u) {
                        int32_t cspan = ws.ht_span[s] ? (int32_t)ws.ht_span[s] : 8;
                        for (uint32_t l = 0; l < nleas; l++) {
                            if (cd < ws.lea_disp[l] + ws.lea_span[l] && cd + cspan > ws.lea_disp[l]) {
                                ws.ht_state[s] = (255u << 24);
                                break;
                            }
                        }
                    }
                }
            }
        }
    }
    if (ws.lea_ovf != 0u) {
        for (uint32_t i = lane; i < n; i += 32u) {
            IrOp o = ops[i];
            if (o.op == IR_LEA && o.r2 == RBP) {
                int32_t bd = (int32_t)(int64_t)o.imm;
                if (bd < 0) {
                    int32_t span = o.aux ? (int32_t)o.aux : 1024;
                    for (uint32_t s = 0; s < 256u; s++) {
                        int32_t cd = ws.ht_disp[s];
                        int32_t cspan = ws.ht_span[s] ? (int32_t)ws.ht_span[s] : 8;
                        if (cd < 0 && cd < bd + span && cd + cspan > bd) {
                            atomicOr(&ws.ht_state[s], 255u << 24);
                        }
                    }
                }
            }
        }
    }
    __syncwarp();
    // Reject any stack slot whose [cd, cd + cspan) overlaps another stack access [od, od + ospan)
    // (e.g., 9..16B SysV struct params unpacked via 64-bit stores at [rbp-24] and read as 32-bit field at [rbp-20]!)
    for (uint32_t s = lane; s < 256u; s += 32u) {
        int32_t cd = ws.ht_disp[s];
        if (cd < 0 && (ws.ht_state[s] >> 24) != 255u) {
            int32_t cspan = ws.ht_span[s] ? (int32_t)ws.ht_span[s] : 8;
            for (uint32_t t = 0; t < 256u; t++) {
                if (t == s) continue;
                int32_t od = ws.ht_disp[t];
                if (od < 0) {
                    int32_t ospan = (int32_t)ws.ht_span[t];
                    if (ospan > 0 && cd < od + ospan && od < cd + cspan) {
                        ws.ht_state[s] = (255u << 24);
                        break;
                    }
                }
            }
        }
    }
    __syncwarp();

    uint64_t t_s2rew = (d_opt_tr && lane == 0) ? clock64() : 0ULL;
    static const uint8_t CALLEE_REGS[5] = {RBX, R12, R13, R14, R15};

    // =========================================================================
    // -O1 PATH: 100% UNCHANGED ORIGINAL TOP-5 CALLEE-SAVED PROMOTION & STEP 3
    // =========================================================================
    if (!is_o2) {
        int32_t prom_disp[5];
        uint8_t prom_kind[5];
        int nprom = 0;

        for (int r = 0; r < 5; r++) {
            uint32_t best_u = 1u;
            int32_t  best_s = -1;
            for (uint32_t s = lane; s < 256u; s += 32u) {
                if (ws.ht_disp[s] < 0) {
                    uint32_t st = ws.ht_state[s];
                    uint8_t k = (uint8_t)(st >> 24);
                    uint32_t u = st & 0x00FFFFFFu;
                    if (k >= 1u && k <= 3u && u > best_u) {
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
            prom_disp[nprom] = ws.ht_disp[best_s];
            prom_kind[nprom] = (uint8_t)(ws.ht_state[best_s] >> 24);
            __syncwarp();
            if (lane == 0) ws.ht_state[best_s] = (254u << 24);
            __syncwarp();
            nprom++;
        }

        if (nprom == 0) {
            if (d_opt_tr && lane == 0) {
                uint64_t t_end = clock64();
                uint32_t kclk = (uint32_t)((t_end - t_all) >> 10);
                if (kclk > atomicMax(&d_opt_tr->max_kclk, kclk)) {
                    d_opt_tr->tu_id = d_jobs[jid].tu_id; d_opt_tr->sym_id = d_jobs[jid].sym_id; d_opt_tr->ir_len = n;
                    d_opt_tr->s0_kclk = (uint32_t)((t_s1 - t_s0) >> 10);
                    d_opt_tr->s1_kclk = (uint32_t)((t_s2cand - t_s1) >> 10);
                    d_opt_tr->s2_setjmp_kclk = 0u;
                    d_opt_tr->s2_cand_kclk = (uint32_t)((t_s2lea - t_s2cand) >> 10);
                    d_opt_tr->s2_lea_kclk = (uint32_t)((t_s2rew - t_s2lea) >> 10);
                    d_opt_tr->s2_rew_kclk = 0u; d_opt_tr->s3_kclk = 0u; d_opt_tr->nc = ws.n_leas;
                }
            }
            return;
        }

        uint32_t used_mask = 0u;
        if (lane == 0) {
            for (uint32_t i = 0; i < 8u && i < n; i++) {
                if (ops[i].op == IR_PROLOGUE_SUB_RSP) {
                    uint32_t orig_frame = (uint32_t)ops[i].imm;
                    uint32_t save_bytes = ((uint32_t)nprom * 8u + 15u) & ~15u;
                    ops[i].imm = orig_frame + save_bytes;
                    fm.callee_save_base = -(int32_t)(orig_frame + 8);
                    used_mask = (1u << nprom) - 1u;
                    fm.used_callee_mask = (uint8_t)used_mask;
                    break;
                }
            }
        }
        used_mask = __shfl_sync(0xFFFFFFFFu, used_mask, 0);
        if (used_mask == 0u) return;

        // Step 2D (32-lane coalesced): Rewrite promoted local accesses
        for (uint32_t i = lane; i < n; i += 32u) {
            IrOp o = ops[i];
            uint8_t op = o.op;
            if ((o.flags & 0x30u) != 0) continue;
            if ((op == IR_MOV_RM64 || op == IR_MOVSXD_RM || op == IR_MOV_RM32) && o.r2 == RBP) {
                int32_t d = (int32_t)(int64_t)o.imm;
                for (int r = 0; r < nprom; r++) {
                    if (prom_disp[r] == d) {
                        uint8_t preg = CALLEE_REGS[r];
                        if (op == IR_MOV_RM64) ops[i] = {IR_MOV_RR64, o.r1, preg, o.flags, 0, 0};
                        else if (op == IR_MOVSXD_RM) ops[i] = {IR_MOVSXD_RR, o.r1, preg, o.flags, 0, 0};
                        else ops[i] = {IR_MOV_RR32, o.r1, preg, o.flags, 0, 0};
                        break;
                    }
                }
            } else if ((op == IR_MOV_MR64 || op == IR_MOV_MR32) && o.r1 == RBP) {
                int32_t d = (int32_t)(int64_t)o.imm;
                for (int r = 0; r < nprom; r++) {
                    if (prom_disp[r] == d) {
                        uint8_t preg = CALLEE_REGS[r];
                        if (op == IR_MOV_MR64) ops[i] = {IR_MOV_RR64, preg, o.r2, o.flags, 0, 0};
                        else if (prom_kind[r] == 2) ops[i] = {IR_MOVSXD_RR, preg, o.r2, o.flags, 0, 0};
                        else ops[i] = {IR_MOV_RR32, preg, o.r2, o.flags, 0, 0};
                        break;
                    }
                }
            }
        }
        __syncwarp();

        uint64_t t_s3 = (d_opt_tr && lane == 0) ? clock64() : 0ULL;
        // Step 3 (32-lane L1-tiled chunk-parallel): Original Post-RegAlloc Peephole Pass
        auto is_prom_reg = [](uint8_t r) -> bool {
            return r == RBX || r == R12 || r == R13 || r == R14 || r == R15;
        };
        auto is_load_from_prom = [&](const IrOp& o) -> bool {
            return (o.op == IR_MOV_RR64 || o.op == IR_MOV_RR32 || o.op == IR_MOVSXD_RR) &&
                   o.r1 == RAX && is_prom_reg(o.r2);
        };
        for (uint32_t tbase = 0; tbase < n; tbase += tile_stride) {
            uint32_t c_s = (n < 256u) ? (lane == 0u ? 0u : n) : (tbase + lane * lane_chunk);
            uint32_t c_e = (c_s + lane_chunk < n) ? (c_s + lane_chunk) : n;
            for (uint32_t i = c_s; i < c_e; i++) {
                uint8_t op = ops[i].op;
                if ((ops[i].flags & 0x30u) != 0) continue;
                if (op != IR_MOV_RR64 && op != IR_MOV_RR32 && op != IR_MOVSXD_RR) continue;

                // 3A: Store-reload / copy-back elimination
                if (i + 1 < c_e && !is_tgt_c(i+1) &&
                    ((op == IR_MOV_RR64 && ops[i+1].op == IR_MOV_RR64) ||
                     (op == IR_MOV_RR32 && ops[i+1].op == IR_MOV_RR32)) &&
                    ops[i].r1 == ops[i+1].r2 && ops[i].r2 == ops[i+1].r1) {
                    ops[i+1].op = IR_NOP;
                    continue;
                }

                // 3B: MOV RAX, p; CMP_RI64/32 RAX, imm (flags&4) -> CMP_RI p, imm
                if (is_load_from_prom(ops[i]) && i + 1 < c_e && !is_tgt_c(i+1) &&
                    (ops[i+1].op == IR_CMP_RI64 || ops[i+1].op == IR_CMP_RI32) &&
                    ops[i+1].r1 == RAX && (ops[i+1].flags & 4u)) {
                    uint8_t p = ops[i].r2;
                    ops[i].op = IR_NOP;
                    ops[i+1].r1 = p;
                    continue;
                }

                // 3C/3D: Promoted-register binary compare/ALU fusion
                if (is_load_from_prom(ops[i]) && i + 4 < c_e &&
                    !is_tgt_c(i+1) && !is_tgt_c(i+2) && !is_tgt_c(i+3) && !is_tgt_c(i+4) &&
                    ops[i+1].op == IR_MOV_RR64 && ops[i+1].r1 == RCX && ops[i+1].r2 == RAX &&
                    is_load_from_prom(ops[i+2]) && ops[i+3].op == IR_NOP) {
                    uint8_t p1 = ops[i].r2;
                    uint8_t p2 = ops[i+2].r2;
                    uint8_t op4 = ops[i+4].op;
                    if ((op4 == IR_CMP_RR64 || op4 == IR_CMP_RR32) &&
                        ops[i+4].r1 == RCX && ops[i+4].r2 == RAX && (ops[i+4].flags & 4u)) {
                        ops[i].op = IR_NOP; ops[i+1].op = IR_NOP; ops[i+2].op = IR_NOP;
                        ops[i+4].r1 = p1; ops[i+4].r2 = p2;
                        continue;
                    }
                    if ((op4 == IR_ADD_RR64 || op4 == IR_ADD_RR32 || op4 == IR_AND_RR64 || op4 == IR_AND_RR32 ||
                         op4 == IR_OR_RR64  || op4 == IR_OR_RR32  || op4 == IR_XOR_RR64 || op4 == IR_XOR_RR32 ||
                         op4 == IR_IMUL_RR64 || op4 == IR_IMUL_RR32) &&
                        ops[i+4].r1 == RAX && ops[i+4].r2 == RCX) {
                        ops[i].op = IR_NOP; ops[i+1].op = IR_NOP;
                        ops[i+4].r2 = p1;
                        continue;
                    }
                    if (i + 5 < c_e && !is_tgt_c(i+5) &&
                        ((op4 == IR_SUB_RR64 && ops[i+5].op == IR_MOV_RR64) ||
                         (op4 == IR_SUB_RR32 && ops[i+5].op == IR_MOV_RR32)) &&
                        ops[i+4].r1 == RCX && ops[i+4].r2 == RAX &&
                        ops[i+5].r1 == RAX && ops[i+5].r2 == RCX) {
                        ops[i+1].op = IR_NOP; ops[i+2].op = IR_NOP; ops[i+5].op = IR_NOP;
                        ops[i+4].r1 = RAX; ops[i+4].r2 = p2;
                        continue;
                    }
                }

                // 3E: Direct in-place promoted-register update
                if (op == IR_MOV_RR64 && ops[i].r1 == RAX && is_prom_reg(ops[i].r2) &&
                    i + 2 < c_e && !is_tgt_c(i+1) && !is_tgt_c(i+2) &&
                    (ops[i+1].op == IR_ADD_RI64 || ops[i+1].op == IR_SUB_RI64) && ops[i+1].r1 == RAX &&
                    ops[i+2].op == IR_MOV_RR64 && ops[i+2].r1 == ops[i].r2 && ops[i+2].r2 == RAX) {
                    uint8_t p = ops[i].r2;
                    uint8_t aop = ops[i+1].op;
                    uint64_t imm = ops[i+1].imm;
                    ops[i]   = {aop, p, 0, ops[i].flags, 0, imm};
                    ops[i+1] = {IR_MOV_RR64, RAX, p, 0, 0, 0};
                    ops[i+2].op = IR_NOP;
                    continue;
                }
            }
        }
        __syncwarp();
        if (d_opt_tr && lane == 0) {
            uint64_t t_end = clock64();
            uint32_t kclk = (uint32_t)((t_end - t_all) >> 10);
            if (kclk > atomicMax(&d_opt_tr->max_kclk, kclk)) {
                d_opt_tr->tu_id = d_jobs[jid].tu_id; d_opt_tr->sym_id = d_jobs[jid].sym_id; d_opt_tr->ir_len = n;
                d_opt_tr->s0_kclk = (uint32_t)((t_s1 - t_s0) >> 10);
                d_opt_tr->s1_kclk = (uint32_t)((t_s2cand - t_s1) >> 10);
                d_opt_tr->s2_setjmp_kclk = 0u;
                d_opt_tr->s2_cand_kclk = (uint32_t)((t_s2lea - t_s2cand) >> 10);
                d_opt_tr->s2_lea_kclk = (uint32_t)((t_s2rew - t_s2lea) >> 10);
                d_opt_tr->s2_rew_kclk = (uint32_t)((t_s3 - t_s2rew) >> 10);
                d_opt_tr->s3_kclk = (uint32_t)((t_end - t_s3) >> 10);
                d_opt_tr->nc = ws.n_leas;
            }
        }
        return;
    }

    // =========================================================================
    // -O2/-O3 PATH: MULTI-CLASS GP (UP TO 11 REGS) + XMM (UP TO 14 REGS)
    //               PROMOTION & AGGRESSIVE GP/XMM SHUTTLE-COPY PEEPHOLE PASS
    // =========================================================================

    // Step 2C-O2a: Detect contiguous prologue parameter-save region & exact GP/XMM register usage masks
    uint32_t prologue_end = 0u;
    int32_t  prologue_sub_idx = -1;
    if (lane == 0u) {
        for (uint32_t i = 0u; i < 8u && i < n; i++) {
            if (ops[i].op == IR_PROLOGUE_SUB_RSP) { prologue_sub_idx = (int32_t)i; break; }
        }
        if (n >= 3u &&
            ops[0].op == IR_PUSH && ops[0].r1 == RBP &&
            ops[1].op == IR_MOV_RR64 && ops[1].r1 == RBP && ops[1].r2 == RSP &&
            ops[2].op == IR_PROLOGUE_SUB_RSP)
        {
            uint32_t p = 3u;
            while (p < n && !is_tgt_c(p)) {
                const IrOp& o = ops[p];
                uint8_t op = o.op;
                if (op == IR_NOP) { p++; continue; }
                if ((o.flags & 0x30u) == 0u) {
                    if ((op == IR_MOV_MR64 || op == IR_MOV_MR32 || op == IR_MOV_MR16 || op == IR_MOV_MR8) &&
                        o.r1 == RBP && (int32_t)(int64_t)o.imm < 0 &&
                        (o.r2 == RDI || o.r2 == RSI || o.r2 == RDX || o.r2 == RCX || o.r2 == R8 || o.r2 == R9)) {
                        p++; continue;
                    }
                    if ((op == IR_MOVSD_MX || op == IR_MOVSS_MX) &&
                        o.r1 == RBP && (int32_t)(int64_t)o.imm < 0 && o.r2 < 8u) {
                        p++; continue;
                    }
                    if ((op == IR_MOVSD_RR || op == IR_MOVSS_RR) && o.r2 < 8u) {
                        p++; continue;
                    }
                }
                break;
            }
            prologue_end = p;
        }
    }
    prologue_end     = __shfl_sync(0xFFFFFFFFu, prologue_end, 0);
    prologue_sub_idx = __shfl_sync(0xFFFFFFFFu, prologue_sub_idx, 0);

    uint32_t my_full_gp = 0u, my_body_gp = 0u, my_full_xmm = 0u;
    for (uint32_t i = lane; i < n; i += 32u) {
        uint16_t gu, gd, xu, xd;
        bool wf, rf;
        regalloc_op_effects(ops[i], gu, gd, xu, xd, wf, rf);
        uint32_t g = (uint32_t)(gu | gd);
        my_full_gp  |= g;
        if (i >= prologue_end) my_body_gp |= g;
        my_full_xmm |= (uint32_t)(xu | xd);
    }
    if (lane == 0u && prologue_sub_idx >= 0) {
        const IrOp& po = ops[prologue_sub_idx];
        if (po.r2 != 0u || po.aux > 16u) {
            my_full_gp |= (1u << R11);
            my_body_gp |= (1u << R11);
        }
    }
    for (int off = 16; off > 0; off >>= 1) {
        my_full_gp  |= __shfl_xor_sync(0xFFFFFFFFu, my_full_gp, off);
        my_body_gp  |= __shfl_xor_sync(0xFFFFFFFFu, my_body_gp, off);
        my_full_xmm |= __shfl_xor_sync(0xFFFFFFFFu, my_full_xmm, off);
    }

    // Step 2C-O2b (32-lane warp reduction): Select up to 11 hottest GP locals
    int32_t cand_disp[11];
    uint8_t cand_kind[11];
    int ncand = 0;
    const int max_gp_pick = has_call_or_asm ? 5 : 11;
    for (int r = 0; r < max_gp_pick; r++) {
        uint32_t best_u = 1u;
        int32_t  best_s = -1;
        for (uint32_t s = lane; s < 256u; s += 32u) {
            if (ws.ht_disp[s] < 0) {
                uint32_t st = ws.ht_state[s];
                uint8_t k = (uint8_t)(st >> 24);
                uint32_t u = st & 0x00FFFFFFu;
                if (k >= 1u && k <= 3u && u > best_u) {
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
        cand_disp[ncand] = ws.ht_disp[best_s];
        cand_kind[ncand] = (uint8_t)(ws.ht_state[best_s] >> 24);
        __syncwarp();
        if (lane == 0u) ws.ht_state[best_s] = (254u << 24);
        __syncwarp();
        ncand++;
    }

    // Step 2C-O2c: Assign physical GP registers (Caller-saved first on call-free funcs, then Callee-saved)
    // Guaranteed 100% immune to prologue parameter swap hazards & verifier callee-mask invariants!
    int32_t prom_disp[11];
    uint8_t prom_kind[11];
    uint8_t prom_reg[11];
    int     nprom = 0;
    uint32_t prom_gp_mask = 0u;

    if (lane == 0u && ncand > 0) {
        static const uint8_t CALLER_POOL[6] = {R8, R9, R10, R11, RSI, RDI};

        // Analyze prologue writes & self-bindable incoming parameter slots
        int32_t pro_written[16];
        int     n_pro_written = 0;
        int32_t self_bind_disp[16];
        uint8_t reg_pro_reads[16];
        #pragma unroll
        for (int r = 0; r < 16; r++) { self_bind_disp[r] = 0; reg_pro_reads[r] = 0u; }

        if (!has_call_or_asm && prologue_end > 3u) {
            for (uint32_t p = 3u; p < prologue_end; p++) {
                const IrOp& o = ops[p];
                if ((o.op == IR_MOV_MR64 || o.op == IR_MOV_MR32 || o.op == IR_MOV_MR16 || o.op == IR_MOV_MR8) &&
                    o.r1 == RBP && (o.flags & 0x30u) == 0u) {
                    int32_t d = (int32_t)(int64_t)o.imm;
                    if (d < 0 && n_pro_written < 16) pro_written[n_pro_written++] = d;
                    if (o.r2 < 16u) reg_pro_reads[o.r2]++;
                }
            }
            for (uint32_t p = 3u; p < prologue_end; p++) {
                const IrOp& o = ops[p];
                if ((o.op == IR_MOV_MR64 || o.op == IR_MOV_MR32) &&
                    o.r1 == RBP && (o.flags & 0x30u) == 0u) {
                    int32_t d = (int32_t)(int64_t)o.imm;
                    uint8_t r = o.r2;
                    if (d < 0 && (r == RDI || r == RSI || r == R8 || r == R9) &&
                        (my_body_gp & (1u << r)) == 0u && reg_pro_reads[r] == 1u) {
                        int d_writes = 0;
                        for (int k = 0; k < n_pro_written; k++) {
                            if (pro_written[k] == d) d_writes++;
                        }
                        if (d_writes == 1) self_bind_disp[r] = d;
                    }
                }
            }
        }

        auto is_pro_written = [&](int32_t d) -> bool {
            for (int k = 0; k < n_pro_written; k++) {
                if (pro_written[k] == d) return true;
            }
            return false;
        };

        uint8_t assigned[11];
        for (int i = 0; i < ncand; i++) assigned[i] = 255u;

        uint32_t free_full_cs = 0u;
        uint32_t free_body_cs = 0u;
        if (!has_call_or_asm) {
            for (int c = 0; c < 6; c++) {
                uint8_t r = CALLER_POOL[c];
                if ((my_full_gp & (1u << r)) == 0u) free_full_cs |= (1u << r);
                else if ((my_body_gp & (1u << r)) == 0u) free_body_cs |= (1u << r);
            }
        }
        uint32_t free_callee = 0u;
        if (prologue_sub_idx >= 0) {
            for (int c = 0; c < 5; c++) {
                uint8_t r = CALLEE_REGS[c];
                if ((my_full_gp & (1u << r)) == 0u) free_callee |= (1u << c);
            }
        }

        // Pass 1: Self-bind incoming param slots to their own incoming register (zero move / zero swap hazard!)
        if (!has_call_or_asm && free_body_cs != 0u) {
            for (int i = 0; i < ncand; i++) {
                int32_t d = cand_disp[i];
                for (int c = 0; c < 6; c++) {
                    uint8_t r = CALLER_POOL[c];
                    if ((free_body_cs & (1u << r)) != 0u && self_bind_disp[r] == d) {
                        assigned[i] = r;
                        free_body_cs &= ~(1u << r);
                        break;
                    }
                }
            }
        }

        // Pass 2: Assign completely unused caller-saved regs (never touched in prologue OR body) to any slot
        if (free_full_cs != 0u) {
            for (int i = 0; i < ncand; i++) {
                if (assigned[i] != 255u) continue;
                for (int c = 0; c < 6; c++) {
                    uint8_t r = CALLER_POOL[c];
                    if ((free_full_cs & (1u << r)) != 0u) {
                        assigned[i] = r;
                        free_full_cs &= ~(1u << r);
                        break;
                    }
                }
            }
        }

        // Pass 3: Assign body-unused caller-saved regs (read in prologue only) ONLY to non-prologue-written locals
        if (free_body_cs != 0u) {
            for (int i = 0; i < ncand; i++) {
                if (assigned[i] != 255u || is_pro_written(cand_disp[i])) continue;
                for (int c = 0; c < 6; c++) {
                    uint8_t r = CALLER_POOL[c];
                    if ((free_body_cs & (1u << r)) != 0u) {
                        assigned[i] = r;
                        free_body_cs &= ~(1u << r);
                        break;
                    }
                }
            }
        }

        // Pass 4: Assign callee-saved regs {RBX, R12, R13, R14, R15} to remaining unassigned hot slots
        uint8_t callee_mask = 0u;
        int ncallee_used = 0;
        if (free_callee != 0u) {
            for (int i = 0; i < ncand; i++) {
                if (assigned[i] != 255u) continue;
                for (int c = 0; c < 5; c++) {
                    if ((free_callee & (1u << c)) != 0u) {
                        assigned[i] = CALLEE_REGS[c];
                        free_callee &= ~(1u << c);
                        callee_mask |= (uint8_t)(1u << c);
                        ncallee_used++;
                        break;
                    }
                }
            }
        }

        for (int i = 0; i < ncand; i++) {
            if (assigned[i] != 255u) {
                prom_disp[nprom] = cand_disp[i];
                prom_kind[nprom] = cand_kind[i];
                prom_reg[nprom]  = assigned[i];
                prom_gp_mask    |= (1u << assigned[i]);
                nprom++;
            }
        }

        if (ncallee_used > 0 && prologue_sub_idx >= 0) {
            uint32_t orig_frame = (uint32_t)ops[prologue_sub_idx].imm;
            uint32_t save_bytes = ((uint32_t)ncallee_used * 8u + 15u) & ~15u;
            ops[prologue_sub_idx].imm = orig_frame + save_bytes;
            fm.callee_save_base = -(int32_t)(orig_frame + 8u);
            fm.used_callee_mask = callee_mask;
        } else {
            fm.callee_save_base = 0;
            fm.used_callee_mask = 0u;
        }
    }

    nprom        = __shfl_sync(0xFFFFFFFFu, nprom, 0);
    prom_gp_mask = __shfl_sync(0xFFFFFFFFu, prom_gp_mask, 0);
    for (int r = 0; r < nprom; r++) {
        prom_disp[r] = __shfl_sync(0xFFFFFFFFu, prom_disp[r], 0);
        prom_kind[r] = (uint8_t)__shfl_sync(0xFFFFFFFFu, (uint32_t)prom_kind[r], 0);
        prom_reg[r]  = (uint8_t)__shfl_sync(0xFFFFFFFFu, (uint32_t)prom_reg[r], 0);
    }

    // Step 2C-O2d: Promote remaining clean 4B/8B XMM FP slots into unused XMM2..XMM15 on call-free functions
    int32_t xprom_disp[14];
    uint8_t xprom_kind[14]; // 5 = double (8B), 6 = float (4B)
    uint8_t xprom_reg[14];
    int     nxprom = 0;
    if (!has_call_or_asm && (env.compile_flags & CF_NO_SSE) == 0u) {
        uint32_t avail_xmm = (~my_full_xmm) & 0xFFFCu; // XMM2..XMM15
        while (avail_xmm != 0u && nxprom < 14) {
            uint32_t best_u = 1u;
            int32_t  best_s = -1;
            for (uint32_t s = lane; s < 256u; s += 32u) {
                if (ws.ht_disp[s] < 0) {
                    uint32_t st = ws.ht_state[s];
                    uint8_t k = (uint8_t)(st >> 24);
                    uint32_t u = st & 0x00FFFFFFu;
                    if ((k == 5u || k == 6u) && u > best_u) {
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
            int xb = __ffs(avail_xmm) - 1;
            avail_xmm &= (avail_xmm - 1u);
            xprom_disp[nxprom] = ws.ht_disp[best_s];
            xprom_kind[nxprom] = (uint8_t)(ws.ht_state[best_s] >> 24);
            xprom_reg[nxprom]  = (uint8_t)xb;
            __syncwarp();
            if (lane == 0u) ws.ht_state[best_s] = (254u << 24);
            __syncwarp();
            nxprom++;
        }
    }

    // Step 2D-O2 (32-lane coalesced): Rewrite promoted GP & XMM local accesses
    if (nprom > 0 || nxprom > 0) {
        for (uint32_t i = lane; i < n; i += 32u) {
            IrOp o = ops[i];
            uint8_t op = o.op;
            if ((o.flags & 0x30u) != 0) continue;
            if (nprom > 0) {
                if ((op == IR_MOV_RM64 || op == IR_MOVSXD_RM || op == IR_MOV_RM32) && o.r2 == RBP) {
                    int32_t d = (int32_t)(int64_t)o.imm;
                    for (int r = 0; r < nprom; r++) {
                        if (prom_disp[r] == d) {
                            uint8_t preg = prom_reg[r];
                            if (op == IR_MOV_RM64) {
                                ops[i] = (o.r1 == preg) ? IrOp{IR_NOP, 0, 0, o.flags, 0, 0}
                                                        : IrOp{IR_MOV_RR64, o.r1, preg, o.flags, 0, 0};
                            } else if (op == IR_MOVSXD_RM) {
                                ops[i] = {IR_MOVSXD_RR, o.r1, preg, o.flags, 0, 0};
                            } else {
                                ops[i] = {IR_MOV_RR32, o.r1, preg, o.flags, 0, 0};
                            }
                            break;
                        }
                    }
                    continue;
                }
                if ((op == IR_MOV_MR64 || op == IR_MOV_MR32) && o.r1 == RBP) {
                    int32_t d = (int32_t)(int64_t)o.imm;
                    for (int r = 0; r < nprom; r++) {
                        if (prom_disp[r] == d) {
                            uint8_t preg = prom_reg[r];
                            if (op == IR_MOV_MR64) {
                                ops[i] = (preg == o.r2) ? IrOp{IR_NOP, 0, 0, o.flags, 0, 0}
                                                        : IrOp{IR_MOV_RR64, preg, o.r2, o.flags, 0, 0};
                            } else if (prom_kind[r] == 2u) {
                                ops[i] = {IR_MOVSXD_RR, preg, o.r2, o.flags, 0, 0};
                            } else {
                                ops[i] = {IR_MOV_RR32, preg, o.r2, o.flags, 0, 0};
                            }
                            break;
                        }
                    }
                    continue;
                }
            }
            if (nxprom > 0) {
                if ((op == IR_MOVSD_XM || op == IR_MOVSS_XM) && o.r2 == RBP) {
                    int32_t d = (int32_t)(int64_t)o.imm;
                    for (int r = 0; r < nxprom; r++) {
                        if (xprom_disp[r] == d) {
                            uint8_t xreg = xprom_reg[r];
                            uint8_t mop = (xprom_kind[r] == 5u) ? IR_MOVSD_RR : IR_MOVSS_RR;
                            ops[i] = (o.r1 == xreg) ? IrOp{IR_NOP, 0, 0, o.flags, 0, 0}
                                                    : IrOp{mop, o.r1, xreg, o.flags, 0, 0};
                            break;
                        }
                    }
                } else if ((op == IR_MOVSD_MX || op == IR_MOVSS_MX) && o.r1 == RBP) {
                    int32_t d = (int32_t)(int64_t)o.imm;
                    for (int r = 0; r < nxprom; r++) {
                        if (xprom_disp[r] == d) {
                            uint8_t xreg = xprom_reg[r];
                            uint8_t mop = (xprom_kind[r] == 5u) ? IR_MOVSD_RR : IR_MOVSS_RR;
                            ops[i] = (xreg == o.r2) ? IrOp{IR_NOP, 0, 0, o.flags, 0, 0}
                                                    : IrOp{mop, xreg, o.r2, o.flags, 0, 0};
                            break;
                        }
                    }
                }
            }
        }
        __syncwarp();
    }

    uint64_t t_s3 = (d_opt_tr && lane == 0) ? clock64() : 0ULL;

    // Build per-register promoted kind lookup for Step 3 (0=not promoted, 1=64b, 2=s32, 3=u32)
    uint8_t reg_pk[16];
    #pragma unroll
    for (int r = 0; r < 16; r++) reg_pk[r] = 0u;
    for (int r = 0; r < nprom; r++) reg_pk[prom_reg[r]] = prom_kind[r];

    auto next_op = [&](uint32_t idx, uint32_t c_e) -> int32_t {
        uint32_t k = idx + 1u;
        while (k < c_e && !is_tgt_c(k) && ops[k].op == IR_NOP) k++;
        if (k >= c_e || is_tgt_c(k)) return -1;
        return (int32_t)k;
    };

    auto gp_reg_dead_at = [&](uint8_t reg, uint32_t start_idx, uint32_t c_s, uint32_t limit) -> bool {
        uint16_t bit = (uint16_t)(1u << reg);
        uint32_t k = start_idx;
        bool jumped = false;
        int live_steps = 0;
        for (int tot = 0; tot < 48 && live_steps < 16 && k < limit; tot++) {
            const IrOp& o = ops[k];
            if (o.op == IR_NOP) { k++; continue; }
            if (o.op == IR_JMP) {
                uint32_t tgt = (uint32_t)o.imm;
                if (!jumped && tgt >= c_s && tgt < limit) {
                    jumped = true;
                    k = tgt;
                    continue;
                }
                return false;
            }
            live_steps++;
            uint16_t gu, gd, xu, xd;
            bool wf, rf;
            regalloc_op_effects(o, gu, gd, xu, xd, wf, rf);
            if ((gu & bit) != 0u) return false;
            if ((gd & bit) != 0u) return true;
            if (is_ctrl_flow_op(o.op)) return false;
            k++;
        }
        return false;
    };

    auto xmm_reg_dead_at = [&](uint8_t xreg, uint32_t start_idx, uint32_t c_s, uint32_t limit) -> bool {
        uint16_t bit = (uint16_t)(1u << xreg);
        uint32_t k = start_idx;
        bool jumped = false;
        int live_steps = 0;
        for (int tot = 0; tot < 48 && live_steps < 16 && k < limit; tot++) {
            const IrOp& o = ops[k];
            if (o.op == IR_NOP) { k++; continue; }
            if (o.op == IR_JMP) {
                uint32_t tgt = (uint32_t)o.imm;
                if (!jumped && tgt >= c_s && tgt < limit) {
                    jumped = true;
                    k = tgt;
                    continue;
                }
                return false;
            }
            live_steps++;
            uint16_t gu, gd, xu, xd;
            bool wf, rf;
            regalloc_op_effects(o, gu, gd, xu, xd, wf, rf);
            if ((xu & bit) != 0u) return false;
            if ((xd & bit) != 0u) return true;
            if (is_ctrl_flow_op(o.op)) return false;
            k++;
        }
        return false;
    };

    auto flags_dead_at = [&](uint32_t start_idx, uint32_t c_s, uint32_t limit) -> bool {
        uint32_t k = start_idx;
        bool jumped = false;
        int live_steps = 0;
        for (int tot = 0; tot < 48 && live_steps < 16 && k < limit; tot++) {
            const IrOp& o = ops[k];
            if (o.op == IR_NOP) { k++; continue; }
            if (o.op == IR_JMP) {
                uint32_t tgt = (uint32_t)o.imm;
                if (!jumped && tgt >= c_s && tgt < limit) {
                    jumped = true;
                    k = tgt;
                    continue;
                }
                return false;
            }
            live_steps++;
            uint16_t gu, gd, xu, xd;
            bool wf, rf;
            regalloc_op_effects(o, gu, gd, xu, xd, wf, rf);
            if (rf) return false;
            if (wf) return true;
            if (is_ctrl_flow_op(o.op)) return false;
            k++;
        }
        return false;
    };

    auto is_work_gp = [](uint8_t r) -> bool {
        return r < 16u && r != RAX && r != RSP && r != RBP;
    };

    // Step 3-O2 (3 passes, 32-lane L1-tiled chunk-parallel):
    // Comprehensive GP & XMM shuttle-copy elimination, in-place ALU/FP fusion, push/pop elimination, LEA_SIB!
    for (int pass = 0; pass < 3; pass++) {
        for (uint32_t tbase = 0; tbase < n; tbase += tile_stride) {
            uint32_t c_s = (n < 256u) ? (lane == 0u ? 0u : n) : (tbase + lane * lane_chunk);
            uint32_t c_e = (c_s + lane_chunk < n) ? (c_s + lane_chunk) : n;
            for (uint32_t i = c_s; i < c_e; i++) {
                IrOp o0 = ops[i];
                uint8_t op = o0.op;
                if (op == IR_NOP || (o0.flags & 0x30u) != 0) continue;

                // P0a: Redundant self-moves
                if ((op == IR_MOV_RR64 || op == IR_MOVSD_RR || op == IR_MOVSS_RR) && o0.r1 == o0.r2) {
                    ops[i].op = IR_NOP;
                    continue;
                }

                // P0e: Dead scratch moves into RAX/RCX or XMM0/XMM1
                if ((op == IR_MOVSD_RR || op == IR_MOVSS_RR) && (o0.r1 == XMM0 || o0.r1 == XMM1) &&
                    xmm_reg_dead_at(o0.r1, i + 1u, c_s, c_e)) {
                    ops[i].op = IR_NOP;
                    continue;
                }
                if ((op == IR_MOV_RR64 || op == IR_MOV_RR32 || op == IR_MOVSXD_RR) &&
                    (o0.r1 == RAX || o0.r1 == RCX) &&
                    gp_reg_dead_at(o0.r1, i + 1u, c_s, c_e)) {
                    ops[i].op = IR_NOP;
                    continue;
                }

                // P0b: Redundant `MOV_RR32 r, r` right after a 32-bit zero-extending producer of `r`
                {
                    uint8_t zdst = 0u;
                    if (is_gp_zext32_producer(o0, zdst) && zdst < 16u) {
                        int32_t i1 = next_op(i, c_e);
                        if (i1 >= 0 && ops[i1].op == IR_MOV_RR32 && ops[i1].r1 == zdst && ops[i1].r2 == zdst) {
                            ops[i1].op = IR_NOP;
                        }
                    }
                }

                // P0c: Redundant `MOVSXD_RR RAX, RAX` right before `MOVSXD_RR dst, RAX` when RAX dead
                if (op == IR_MOVSXD_RR && o0.r1 == RAX && o0.r2 == RAX) {
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0 && ops[i1].op == IR_MOVSXD_RR && ops[i1].r2 == RAX &&
                        ops[i1].r1 != RAX && gp_reg_dead_at(RAX, (uint32_t)i1 + 1u, c_s, c_e)) {
                        ops[i].op = IR_NOP;
                        continue;
                    }
                }

                // P0d: Store-reload / copy-back elimination (GP 64/32 & XMM SD/SS across 0+ NOPs)
                if (op == IR_MOV_RR64 || op == IR_MOV_RR32 || op == IR_MOVSD_RR || op == IR_MOVSS_RR) {
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0 && ops[i1].op == op && ops[i1].r1 == o0.r2 && ops[i1].r2 == o0.r1) {
                        bool safe = (op != IR_MOV_RR32) || (o0.r2 == RAX) || (reg_pk[o0.r2] == 3u);
                        if (safe) {
                            ops[i1].op = IR_NOP;
                        }
                    }
                }

                // P4c: `MOV_RR64 RCX, pbase; <COMM_GP64|CMP_RR32/64> ...` (RCX dead)
                if (op == IR_MOV_RR64 && o0.r1 == RCX && is_work_gp(o0.r2) && o0.r2 != RCX) {
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0 && gp_reg_dead_at(RCX, (uint32_t)i1 + 1u, c_s, c_e)) {
                        if (is_comm_gp64(ops[i1].op) && ops[i1].r1 == RAX && ops[i1].r2 == RCX) {
                            ops[i].op = IR_NOP;
                            ops[i1].r2 = o0.r2;
                            continue;
                        }
                        if ((ops[i1].op == IR_CMP_RR32 || ops[i1].op == IR_CMP_RR64) &&
                            ops[i1].r1 == RCX && ops[i1].r2 != RCX) {
                            ops[i].op = IR_NOP;
                            ops[i1].r1 = o0.r2;
                            continue;
                        }
                    }
                }

                // P4b: Scaled-index `IMUL_RRI64 RAX, RAX, {2,4,8}` / `SHL_I64 RAX, {1,2,3}` + `ADD_RR64 RAX, base`
                //      -> `IR_LEA_SIB RAX, base, (scale << 8) | RAX, 0`
                if ((op == IR_IMUL_RRI64 && o0.r1 == RAX && o0.r2 == RAX &&
                     (o0.imm == 2ULL || o0.imm == 4ULL || o0.imm == 8ULL)) ||
                    (op == IR_SHL_I64 && o0.r1 == RAX && (o0.r2 == 1u || o0.r2 == 2u || o0.r2 == 3u))) {
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0 && ops[i1].op == IR_ADD_RR64 && ops[i1].r1 == RAX &&
                        ops[i1].r2 < 16u && ops[i1].r2 != RAX && ops[i1].r2 != RSP &&
                        flags_dead_at((uint32_t)i1 + 1u, c_s, c_e)) {
                        uint32_t sc = (op == IR_SHL_I64) ? (uint32_t)o0.r2
                                                         : (o0.imm == 2ULL ? 1u : (o0.imm == 4ULL ? 2u : 3u));
                        ops[i] = {IR_LEA_SIB, RAX, ops[i1].r2, o0.flags, (sc << 8) | (uint32_t)RAX, 0ULL};
                        ops[i1].op = IR_NOP;
                        continue;
                    }
                }

                // P4a: Register-saved `MOV_RR64/32/MOVSXD RAX, p; PUSH RAX; ...; POP RCX; [ALU RAX, RCX]` elimination
                if ((op == IR_MOV_RR64 || op == IR_MOV_RR32 || op == IR_MOVSXD_RR) &&
                    o0.r1 == RAX && is_work_gp(o0.r2) && o0.r2 != RCX) {
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0 && ops[i1].op == IR_PUSH && ops[i1].r1 == RAX) {
                        uint8_t pbase = o0.r2;
                        uint16_t pbit = (uint16_t)(1u << pbase);
                        uint16_t rsp_bit = (uint16_t)(1u << RSP);
                        int32_t ik = -1;
                        uint32_t scan_end = ((uint32_t)i1 + 18u < c_e) ? ((uint32_t)i1 + 18u) : c_e;
                        for (uint32_t k = (uint32_t)i1 + 1u; k < scan_end; k++) {
                            if (is_tgt_c(k)) break;
                            const IrOp& ok = ops[k];
                            if (ok.op == IR_NOP) continue;
                            if (ok.op == IR_POP && ok.r1 == RCX) { ik = (int32_t)k; break; }
                            if (is_ctrl_flow_op(ok.op) || ok.op == IR_PUSH || ok.op == IR_POP) break;
                            uint16_t gu, gd, xu, xd;
                            bool wf, rf;
                            regalloc_op_effects(ok, gu, gd, xu, xd, wf, rf);
                            if ((gd & pbit) != 0u || ((gu | gd) & rsp_bit) != 0u) break;
                        }
                        if (ik > i1) {
                            bool rax_dead_inner = gp_reg_dead_at(RAX, (uint32_t)i1 + 1u, c_s, (uint32_t)ik);
                            int32_t ia = next_op((uint32_t)ik, c_e);
                            bool full_64_ok = (op == IR_MOV_RR64) ||
                                              (op == IR_MOVSXD_RR && reg_pk[pbase] == 2u) ||
                                              (op == IR_MOV_RR32  && reg_pk[pbase] == 3u);
                            if (ia >= 0 && ops[ia].r1 == RAX && ops[ia].r2 == RCX &&
                                ((is_comm_gp32(ops[ia].op)) || (is_comm_gp64(ops[ia].op) && full_64_ok)) &&
                                gp_reg_dead_at(RCX, (uint32_t)ia + 1u, c_s, c_e)) {
                                if (rax_dead_inner) ops[i].op = IR_NOP;
                                ops[i1].op = IR_NOP;
                                ops[ik].op = IR_NOP;
                                ops[ia].r2 = pbase;
                                continue;
                            } else if (full_64_ok) {
                                if (rax_dead_inner) ops[i].op = IR_NOP;
                                ops[i1].op = IR_NOP;
                                ops[ik] = {IR_MOV_RR64, RCX, pbase, ops[ik].flags, 0, 0};
                                continue;
                            }
                        }
                    }
                }

                // P1: In-place GP unary & immediate updates (64-bit, unsigned 32-bit, signed 32-bit)
                if ((op == IR_MOV_RR64 || op == IR_MOV_RR32 || op == IR_MOVSXD_RR) &&
                    o0.r1 == RAX && is_work_gp(o0.r2)) {
                    uint8_t p = o0.r2;
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0) {
                        const IrOp& o1 = ops[i1];
                        int32_t i2 = next_op((uint32_t)i1, c_e);
                        // 64-bit in-place
                        if (op == IR_MOV_RR64 && is_unary_imm_gp64(o1) && i2 >= 0 &&
                            ops[i2].op == IR_MOV_RR64 && ops[i2].r1 == p && ops[i2].r2 == RAX) {
                            bool rdead = gp_reg_dead_at(RAX, (uint32_t)i2 + 1u, c_s, c_e);
                            IrOp fused = o1;
                            fused.r1 = p;
                            if (fused.op == IR_IMUL_RRI64) fused.r2 = p;
                            fused.flags = (uint8_t)(o0.flags | (o1.flags & ~1u));
                            ops[i] = fused;
                            ops[i1] = rdead ? IrOp{IR_NOP, 0, 0, 0, 0, 0}
                                            : IrOp{IR_MOV_RR64, RAX, p, 0, 0, 0};
                            ops[i2].op = IR_NOP;
                            continue;
                        }
                        // Unsigned 32-bit in-place
                        if (op == IR_MOV_RR32 && is_unary_imm_gp32(o1) && i2 >= 0 &&
                            ops[i2].op == IR_MOV_RR32 && ops[i2].r1 == p && ops[i2].r2 == RAX) {
                            bool rdead = gp_reg_dead_at(RAX, (uint32_t)i2 + 1u, c_s, c_e);
                            IrOp fused = o1;
                            fused.r1 = p;
                            if (fused.op == IR_IMUL_RRI32) fused.r2 = p;
                            fused.flags = (uint8_t)(o0.flags | (o1.flags & ~1u));
                            ops[i] = fused;
                            ops[i1] = rdead ? IrOp{IR_NOP, 0, 0, 0, 0, 0}
                                            : IrOp{IR_MOV_RR32, RAX, p, 0, 0, 0};
                            ops[i2].op = IR_NOP;
                            continue;
                        }
                        // Signed 32-bit `int` increment/decrement (`j++`, `i += 16`)
                        if (op == IR_MOVSXD_RR &&
                            (o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64 ||
                             o1.op == IR_ADD_RI32 || o1.op == IR_SUB_RI32) &&
                            o1.r1 == RAX && i2 >= 0 &&
                            (int64_t)o1.imm >= -2147483648LL && (int64_t)o1.imm <= 2147483647LL) {
                            int32_t i_sx = -1;
                            int32_t i_st = i2;
                            if (ops[i2].op == IR_MOVSXD_RR && ops[i2].r1 == RAX && ops[i2].r2 == RAX) {
                                i_sx = i2;
                                i_st = next_op((uint32_t)i2, c_e);
                            }
                            if (i_st >= 0 && ops[i_st].op == IR_MOVSXD_RR &&
                                ops[i_st].r1 == p && ops[i_st].r2 == RAX) {
                                bool is_64 = (o1.op == IR_ADD_RI64 || o1.op == IR_SUB_RI64);
                                if (!is_64 || flags_dead_at((uint32_t)i_st + 1u, c_s, c_e)) {
                                    bool rdead = gp_reg_dead_at(RAX, (uint32_t)i_st + 1u, c_s, c_e);
                                    uint8_t aop = (o1.op == IR_ADD_RI64 || o1.op == IR_ADD_RI32)
                                                      ? IR_ADD_RI32 : IR_SUB_RI32;
                                    ops[i]  = {aop, p, 0, o0.flags, 0, o1.imm};
                                    ops[i1] = {IR_MOVSXD_RR, p, p, 0, 0, 0};
                                    if (i_sx >= 0) ops[i_sx].op = IR_NOP;
                                    ops[i_st] = rdead ? IrOp{IR_NOP, 0, 0, 0, 0, 0}
                                                      : IrOp{IR_MOV_RR64, RAX, p, 0, 0, 0};
                                    continue;
                                }
                            }
                        }

                        // P2a: `MOV RAX, p; CMP_RI64/32 RAX, imm` -> `CMP_RI p, imm`
                        if ((o1.op == IR_CMP_RI64 || o1.op == IR_CMP_RI32) && o1.r1 == RAX &&
                            ((o1.flags & 4u) != 0u || gp_reg_dead_at(RAX, (uint32_t)i1 + 1u, c_s, c_e))) {
                            bool width_ok = (o1.op == IR_CMP_RI32) ||
                                            (op == IR_MOV_RR64) ||
                                            ((prom_gp_mask & (1u << p)) != 0u);
                            if (width_ok) {
                                ops[i].op = IR_NOP;
                                ops[i1].r1 = p;
                                continue;
                            }
                        }

                        // P2b: `MOV RAX, p1; MOV RCX, RAX; <load RAX>; <CMP/ALU>; [MOV p1, RAX]` (skips 0+ NOPs!)
                        if (o1.op == IR_MOV_RR64 && o1.r1 == RCX && o1.r2 == RAX && p != RCX && i2 >= 0) {
                            const IrOp& o2 = ops[i2];
                            int32_t i3 = next_op((uint32_t)i2, c_e);
                            if (i3 >= 0) {
                                const IrOp& o3 = ops[i3];
                                // Subcase 1: o2 loads from a GP register p2
                                if ((o2.op == IR_MOV_RR64 || o2.op == IR_MOV_RR32 || o2.op == IR_MOVSXD_RR) &&
                                    o2.r1 == RAX && is_work_gp(o2.r2) && o2.r2 != RCX) {
                                    uint8_t p2 = o2.r2;
                                    // Compare: CMP_RR RCX, RAX -> CMP_RR p1, p2
                                    if ((o3.op == IR_CMP_RR64 || o3.op == IR_CMP_RR32) &&
                                        o3.r1 == RCX && o3.r2 == RAX &&
                                        ((o3.flags & 4u) != 0u ||
                                         (gp_reg_dead_at(RAX, (uint32_t)i3 + 1u, c_s, c_e) &&
                                          gp_reg_dead_at(RCX, (uint32_t)i3 + 1u, c_s, c_e)))) {
                                        bool w_ok = (o3.op == IR_CMP_RR32) ||
                                                    ((op == IR_MOV_RR64 || (prom_gp_mask & (1u << p))) &&
                                                     (o2.op == IR_MOV_RR64 || (prom_gp_mask & (1u << p2))));
                                        if (w_ok) {
                                            ops[i].op = IR_NOP;
                                            ops[i1].op = IR_NOP;
                                            ops[i2].op = IR_NOP;
                                            ops[i3].r1 = p;
                                            ops[i3].r2 = p2;
                                            continue;
                                        }
                                    }
                                    // Commutative ALU: ADD/AND/OR/XOR/IMUL RAX, RCX
                                    if ((is_comm_gp64(o3.op) || is_comm_gp32(o3.op)) &&
                                        o3.r1 == RAX && o3.r2 == RCX) {
                                        int32_t i4 = next_op((uint32_t)i3, c_e);
                                        bool is64 = is_comm_gp64(o3.op);
                                        // Check in-place store-back `MOV p1, RAX`
                                        if (i4 >= 0 && ops[i4].r1 == p && ops[i4].r2 == RAX &&
                                            ((is64 && op == IR_MOV_RR64 && o2.op == IR_MOV_RR64 && ops[i4].op == IR_MOV_RR64) ||
                                             (!is64 && op == IR_MOV_RR32 && o2.op == IR_MOV_RR32 && ops[i4].op == IR_MOV_RR32)) &&
                                            gp_reg_dead_at(RCX, (uint32_t)i4 + 1u, c_s, c_e)) {
                                            bool rdead = gp_reg_dead_at(RAX, (uint32_t)i4 + 1u, c_s, c_e);
                                            ops[i]  = {o3.op, p, p2, o0.flags, 0, 0};
                                            ops[i1].op = IR_NOP;
                                            ops[i2].op = IR_NOP;
                                            ops[i3].op = IR_NOP;
                                            ops[i4] = rdead ? IrOp{IR_NOP, 0, 0, 0, 0, 0}
                                                            : IrOp{is64 ? IR_MOV_RR64 : IR_MOV_RR32, RAX, p, 0, 0, 0};
                                            continue;
                                        }
                                        // Otherwise: fold `p1` directly into RHS of ALU (saves 2 moves)
                                        bool w_ok = !is64 || (op == IR_MOV_RR64) || ((prom_gp_mask & (1u << p)) != 0u);
                                        if (w_ok && gp_reg_dead_at(RCX, (uint32_t)i3 + 1u, c_s, c_e)) {
                                            ops[i].op = IR_NOP;
                                            ops[i1].op = IR_NOP;
                                            ops[i3].r2 = p;
                                            continue;
                                        }
                                    }
                                    // Non-commutative SUB: `SUB RCX, RAX; MOV RAX, RCX; [MOV p1, RAX]`
                                    if ((o3.op == IR_SUB_RR64 || o3.op == IR_SUB_RR32) &&
                                        o3.r1 == RCX && o3.r2 == RAX) {
                                        int32_t i4 = next_op((uint32_t)i3, c_e);
                                        bool is64 = (o3.op == IR_SUB_RR64);
                                        if (i4 >= 0 && ops[i4].op == (is64 ? IR_MOV_RR64 : IR_MOV_RR32) &&
                                            ops[i4].r1 == RAX && ops[i4].r2 == RCX) {
                                            int32_t i5 = next_op((uint32_t)i4, c_e);
                                            if (i5 >= 0 && ops[i5].r1 == p && ops[i5].r2 == RAX &&
                                                ((is64 && op == IR_MOV_RR64 && o2.op == IR_MOV_RR64 && ops[i5].op == IR_MOV_RR64) ||
                                                 (!is64 && op == IR_MOV_RR32 && o2.op == IR_MOV_RR32 && ops[i5].op == IR_MOV_RR32)) &&
                                                gp_reg_dead_at(RCX, (uint32_t)i5 + 1u, c_s, c_e)) {
                                                bool rdead = gp_reg_dead_at(RAX, (uint32_t)i5 + 1u, c_s, c_e);
                                                ops[i]  = {o3.op, p, p2, o0.flags, 0, 0};
                                                ops[i1].op = IR_NOP; ops[i2].op = IR_NOP;
                                                ops[i3].op = IR_NOP; ops[i4].op = IR_NOP;
                                                ops[i5] = rdead ? IrOp{IR_NOP, 0, 0, 0, 0, 0}
                                                                : IrOp{is64 ? IR_MOV_RR64 : IR_MOV_RR32, RAX, p, 0, 0, 0};
                                                continue;
                                            }
                                            bool w_ok = !is64 || (o2.op == IR_MOV_RR64) || ((prom_gp_mask & (1u << p2)) != 0u);
                                            if (w_ok && gp_reg_dead_at(RCX, (uint32_t)i4 + 1u, c_s, c_e)) {
                                                ops[i1].op = IR_NOP;
                                                ops[i2].op = IR_NOP;
                                                ops[i3].r1 = RAX;
                                                ops[i3].r2 = p2;
                                                ops[i4].op = IR_NOP;
                                                continue;
                                            }
                                        }
                                    }
                                }
                                // Subcase 2: o2 loads from memory `[base + disp]` (e.g. spilled ChaCha20 state!)
                                if ((o2.op == IR_MOV_RM64 || o2.op == IR_MOV_RM32 || o2.op == IR_MOVSXD_RM) &&
                                    (o2.flags & 0x30u) == 0u && o2.r1 == RAX &&
                                    o2.r2 != RAX && o2.r2 != RCX &&
                                    (is_comm_gp64(o3.op) || is_comm_gp32(o3.op)) &&
                                    o3.r1 == RAX && o3.r2 == RCX) {
                                    bool is64 = is_comm_gp64(o3.op);
                                    int32_t i4 = next_op((uint32_t)i3, c_e);
                                    if (i4 >= 0 && ops[i4].r1 == p && ops[i4].r2 == RAX &&
                                        ((is64 && op == IR_MOV_RR64 && ops[i4].op == IR_MOV_RR64) ||
                                         (!is64 && op == IR_MOV_RR32 && ops[i4].op == IR_MOV_RR32)) &&
                                        gp_reg_dead_at(RAX, (uint32_t)i4 + 1u, c_s, c_e) &&
                                        gp_reg_dead_at(RCX, (uint32_t)i4 + 1u, c_s, c_e)) {
                                        ops[i].op  = IR_NOP;
                                        ops[i1].op = IR_NOP;
                                        ops[i3].r1 = p;
                                        ops[i3].r2 = RAX;
                                        ops[i4].op = IR_NOP;
                                        continue;
                                    }
                                    bool w_ok = !is64 || (op == IR_MOV_RR64) || ((prom_gp_mask & (1u << p)) != 0u);
                                    if (w_ok && gp_reg_dead_at(RCX, (uint32_t)i3 + 1u, c_s, c_e)) {
                                        ops[i].op  = IR_NOP;
                                        ops[i1].op = IR_NOP;
                                        ops[i3].r2 = p;
                                        continue;
                                    }
                                }
                            }
                        }
                    }
                }

                // P3c: `MOV_RM32/64 RCX, [base+disp]; MOV_RR32/64 RAX, p; <COMM_ALU> RAX, RCX` (RCX dead)
                //      -> `MOV_RM32/64 RAX, [base+disp]; <COMM_ALU> RAX, p`
                if ((op == IR_MOV_RM32 || op == IR_MOV_RM64) && o0.r1 == RCX && o0.r2 != RAX && o0.r2 != RCX) {
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0) {
                        const IrOp& o1 = ops[i1];
                        int32_t i2 = next_op((uint32_t)i1, c_e);
                        if (i2 >= 0 &&
                            ((op == IR_MOV_RM32 && (o1.op == IR_MOV_RR32 || o1.op == IR_MOVSXD_RR) && is_comm_gp32(ops[i2].op)) ||
                             (op == IR_MOV_RM64 && o1.op == IR_MOV_RR64 && is_comm_gp64(ops[i2].op))) &&
                            o1.r1 == RAX && is_work_gp(o1.r2) && o1.r2 != RCX &&
                            ops[i2].r1 == RAX && ops[i2].r2 == RCX &&
                            gp_reg_dead_at(RCX, (uint32_t)i2 + 1u, c_s, c_e)) {
                            ops[i].r1  = RAX;
                            ops[i1].op = IR_NOP;
                            ops[i2].r2 = o1.r2;
                            continue;
                        }
                    }
                }

                // P3b: General `MOV_RR64 RCX, RAX; MOV_RR* RAX, p2; <COMM_ALU> RAX, RCX` -> `<COMM_ALU> RAX, p2`
                if (op == IR_MOV_RR64 && o0.r1 == RCX && o0.r2 == RAX) {
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0) {
                        const IrOp& o1 = ops[i1];
                        int32_t i2 = next_op((uint32_t)i1, c_e);
                        if (i2 >= 0 &&
                            (o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32 || o1.op == IR_MOVSXD_RR) &&
                            o1.r1 == RAX && is_work_gp(o1.r2) && o1.r2 != RCX) {
                            const IrOp& o2 = ops[i2];
                            bool match64 = is_comm_gp64(o2.op) &&
                                           (o1.op == IR_MOV_RR64 || (prom_gp_mask & (1u << o1.r2)));
                            bool match32 = is_comm_gp32(o2.op);
                            if ((match64 || match32) && o2.r1 == RAX && o2.r2 == RCX &&
                                gp_reg_dead_at(RCX, (uint32_t)i2 + 1u, c_s, c_e)) {
                                ops[i].op  = IR_NOP;
                                ops[i1].op = IR_NOP;
                                ops[i2].r2 = o1.r2;
                                continue;
                            }
                        }
                    }
                }

                // P3a: 2-op GP copy-shuttle collapse (load/move into RAX -> move to dst, RAX dead)
                if ((op == IR_MOV_RR64 || op == IR_MOV_RR32 || op == IR_MOVSXD_RR ||
                     op == IR_MOV_RI64 || op == IR_MOV_RI32 ||
                     op == IR_MOV_RM64 || op == IR_MOV_RM32 || op == IR_MOVSXD_RM) &&
                    o0.r1 == RAX) {
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0) {
                        const IrOp& o1 = ops[i1];
                        if ((o1.op == IR_MOV_RR64 || o1.op == IR_MOV_RR32 || o1.op == IR_MOVSXD_RR) &&
                            o1.r2 == RAX && is_work_gp(o1.r1) &&
                            gp_reg_dead_at(RAX, (uint32_t)i1 + 1u, c_s, c_e)) {
                            uint8_t dst = o1.r1;
                            if (op == IR_MOV_RR64 && o1.op == IR_MOV_RR64) {
                                ops[i] = (dst == o0.r2) ? IrOp{IR_NOP, 0, 0, o0.flags, 0, 0}
                                                        : IrOp{IR_MOV_RR64, dst, o0.r2, o0.flags, 0, 0};
                                ops[i1].op = IR_NOP;
                                continue;
                            }
                            if (op == IR_MOV_RR32 && (o1.op == IR_MOV_RR32 || o1.op == IR_MOV_RR64)) {
                                ops[i] = {IR_MOV_RR32, dst, o0.r2, o0.flags, 0, 0};
                                ops[i1].op = IR_NOP;
                                continue;
                            }
                            if (op == IR_MOVSXD_RR && (o1.op == IR_MOVSXD_RR || o1.op == IR_MOV_RR64)) {
                                ops[i] = {IR_MOVSXD_RR, dst, o0.r2, o0.flags, 0, 0};
                                ops[i1].op = IR_NOP;
                                continue;
                            }
                            if (op == IR_MOV_RI64 && o1.op == IR_MOV_RR64) {
                                ops[i].r1 = dst;
                                ops[i1].op = IR_NOP;
                                continue;
                            }
                            if (op == IR_MOV_RI64 && o1.op == IR_MOVSXD_RR) {
                                uint64_t sext = (uint64_t)(int64_t)(int32_t)o0.imm;
                                if (((o0.imm == 0ULL) == (sext == 0ULL)) || flags_dead_at((uint32_t)i1 + 1u, c_s, c_e)) {
                                    ops[i] = {IR_MOV_RI64, dst, 0, o0.flags, 0, sext};
                                    ops[i1].op = IR_NOP;
                                    continue;
                                }
                            }
                            if ((op == IR_MOV_RI64 || op == IR_MOV_RI32) && o1.op == IR_MOV_RR32) {
                                uint64_t zext = (uint64_t)(uint32_t)o0.imm;
                                if (((o0.imm == 0ULL) == (zext == 0ULL)) || flags_dead_at((uint32_t)i1 + 1u, c_s, c_e)) {
                                    ops[i] = {IR_MOV_RI32, dst, 0, o0.flags, 0, zext};
                                    ops[i1].op = IR_NOP;
                                    continue;
                                }
                            }
                            if (op == IR_MOV_RM64 && o1.op == IR_MOV_RR64) {
                                ops[i].r1 = dst;
                                ops[i1].op = IR_NOP;
                                continue;
                            }
                            if (op == IR_MOV_RM32 && (o1.op == IR_MOV_RR32 || o1.op == IR_MOV_RR64)) {
                                ops[i].r1 = dst;
                                ops[i1].op = IR_NOP;
                                continue;
                            }
                            if (op == IR_MOVSXD_RM && (o1.op == IR_MOVSXD_RR || o1.op == IR_MOV_RR64)) {
                                ops[i].r1 = dst;
                                ops[i1].op = IR_NOP;
                                continue;
                            }
                        }
                    }
                }

                // =============================================================
                // P5: XMM SHUTTLE-COPY & BINARY FP FUSION (double & float!)
                // =============================================================

                // P5d (Liveness-free commutative chain fold):
                // `MOVS*_RR XMM0, XMM1; MOVS*_RR XMM1, xa; COMM_FP XMM1, XMM0; MOVS*_RR XMM0, XMM1`
                // -> `COMM_FP XMM1, xa; MOVS*_RR XMM0, XMM1` (leaves BOTH XMM0 & XMM1 identical!)
                if ((op == IR_MOVSD_RR || op == IR_MOVSS_RR) && o0.r1 == XMM0 && o0.r2 == XMM1) {
                    const bool is_sd = (op == IR_MOVSD_RR);
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0 && ops[i1].op == op && ops[i1].r1 == XMM1 &&
                        ops[i1].r2 != XMM0 && ops[i1].r2 != XMM1) {
                        uint8_t xa = ops[i1].r2;
                        int32_t i2 = next_op((uint32_t)i1, c_e);
                        if (i2 >= 0 && (is_sd ? is_sd_binop(ops[i2].op) : is_ss_binop(ops[i2].op)) &&
                            is_fp_comm(ops[i2].op) && ops[i2].r1 == XMM1 && ops[i2].r2 == XMM0) {
                            int32_t i3 = next_op((uint32_t)i2, c_e);
                            if (i3 >= 0 && ops[i3].op == op && ops[i3].r1 == XMM0 && ops[i3].r2 == XMM1) {
                                ops[i].op  = IR_NOP;
                                ops[i1].op = IR_NOP;
                                ops[i2].r2 = xa;
                                continue;
                            }
                        }
                    }
                }

                // P5c: Direct XMM RHS fold: `MOVS*_RR XMM0, xb (xb != XMM0); OP XMM1, XMM0` (XMM0 dead)
                //      -> `OP XMM1, xb` (collapses Horner chains & squaring!)
                if ((op == IR_MOVSD_RR || op == IR_MOVSS_RR) && o0.r1 == XMM0 && o0.r2 != XMM0) {
                    const bool is_sd = (op == IR_MOVSD_RR);
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0 && (is_sd ? is_sd_binop(ops[i1].op) : is_ss_binop(ops[i1].op)) &&
                        ops[i1].r1 == XMM1 && ops[i1].r2 == XMM0 &&
                        xmm_reg_dead_at(XMM0, (uint32_t)i1 + 1u, c_s, c_e)) {
                        ops[i].op  = IR_NOP;
                        ops[i1].r2 = o0.r2;
                        continue;
                    }
                    // Also `MOVS*_RR XMM0, xb; MOVS*_MX [base+disp], XMM0` (XMM0 dead) -> `MOVS*_MX [base+disp], xb`
                    if (i1 >= 0 && ops[i1].op == (is_sd ? IR_MOVSD_MX : IR_MOVSS_MX) &&
                        (ops[i1].flags & 0x30u) == 0u && ops[i1].r2 == XMM0 &&
                        xmm_reg_dead_at(XMM0, (uint32_t)i1 + 1u, c_s, c_e)) {
                        ops[i].op  = IR_NOP;
                        ops[i1].r2 = o0.r2;
                        continue;
                    }
                }

                // P5a: 2-op XMM shuttle collapse (write XMM0/XMM1 -> copy to xd, src scratch dead)
                if ((op == IR_MOVSD_RR || op == IR_MOVSD_XM || op == IR_MOVQ_XR ||
                     op == IR_CVTSI2SD64 || op == IR_CVTSS2SD) &&
                    (o0.r1 == XMM0 || o0.r1 == XMM1)) {
                    uint8_t xtmp = o0.r1;
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0 && ops[i1].op == IR_MOVSD_RR && ops[i1].r2 == xtmp && ops[i1].r1 != xtmp &&
                        xmm_reg_dead_at(xtmp, (uint32_t)i1 + 1u, c_s, c_e)) {
                        uint8_t xd = ops[i1].r1;
                        if (op == IR_MOVSD_RR && xd == o0.r2) {
                            ops[i].op = IR_NOP;
                        } else {
                            ops[i].r1 = xd;
                        }
                        ops[i1].op = IR_NOP;
                        continue;
                    }
                }
                if ((op == IR_MOVSS_RR || op == IR_MOVSS_XM || op == IR_MOVD_XR ||
                     op == IR_CVTSI2SS64 || op == IR_CVTSD2SS) &&
                    (o0.r1 == XMM0 || o0.r1 == XMM1)) {
                    uint8_t xtmp = o0.r1;
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0 && ops[i1].op == IR_MOVSS_RR && ops[i1].r2 == xtmp && ops[i1].r1 != xtmp &&
                        xmm_reg_dead_at(xtmp, (uint32_t)i1 + 1u, c_s, c_e)) {
                        uint8_t xd = ops[i1].r1;
                        if (op == IR_MOVSS_RR && xd == o0.r2) {
                            ops[i].op = IR_NOP;
                        } else {
                            ops[i].r1 = xd;
                        }
                        ops[i1].op = IR_NOP;
                        continue;
                    }
                }

                // P5b: Binary FP shuttle fusion starting at `MOVS*_RR XMM1, xa`
                if ((op == IR_MOVSD_RR || op == IR_MOVSS_RR) && o0.r1 == XMM1) {
                    const bool is_sd = (op == IR_MOVSD_RR);
                    const uint8_t mov_op = is_sd ? IR_MOVSD_RR : IR_MOVSS_RR;
                    const uint8_t ucom_op = is_sd ? IR_UCOMISD : IR_UCOMISS;
                    uint8_t xa = o0.r2;
                    int32_t i1 = next_op(i, c_e);
                    if (i1 >= 0) {
                        const IrOp& o1 = ops[i1];
                        // Form X1d (Squaring / self-op): `MOV XMM1, XMM0; OP XMM1, XMM0; MOV XMM0, XMM1`
                        if (xa == XMM0 && (is_sd ? is_sd_binop(o1.op) : is_ss_binop(o1.op)) &&
                            o1.r1 == XMM1 && o1.r2 == XMM0) {
                            int32_t i2 = next_op((uint32_t)i1, c_e);
                            if (i2 >= 0 && ops[i2].op == mov_op && ops[i2].r1 == XMM0 && ops[i2].r2 == XMM1 &&
                                xmm_reg_dead_at(XMM1, (uint32_t)i2 + 1u, c_s, c_e)) {
                                ops[i] = {o1.op, XMM0, XMM0, o0.flags, 0, 0};
                                ops[i1].op = IR_NOP;
                                ops[i2].op = IR_NOP;
                                continue;
                            }
                        }
                        // Form X1e (Already-folded RHS `MOV XMM1, xa; OP XMM1, xb; MOV xd, XMM1`):
                        if (xa != XMM0 && xa != XMM1 &&
                            (is_sd ? is_sd_binop(o1.op) : is_ss_binop(o1.op)) &&
                            o1.r1 == XMM1 && o1.r2 != XMM0 && o1.r2 != XMM1) {
                            uint8_t xb = o1.r2;
                            int32_t i2 = next_op((uint32_t)i1, c_e);
                            if (i2 >= 0 && ops[i2].op == mov_op && ops[i2].r2 == XMM1 &&
                                ops[i2].r1 != XMM1 &&
                                xmm_reg_dead_at(XMM1, (uint32_t)i2 + 1u, c_s, c_e)) {
                                uint8_t xd = ops[i2].r1;
                                if (xd == xa) {
                                    ops[i] = {o1.op, xa, xb, o0.flags, 0, 0};
                                    ops[i1].op = IR_NOP; ops[i2].op = IR_NOP;
                                    continue;
                                }
                                if (xd == xb && is_fp_comm(o1.op)) {
                                    ops[i] = {o1.op, xb, xa, o0.flags, 0, 0};
                                    ops[i1].op = IR_NOP; ops[i2].op = IR_NOP;
                                    continue;
                                }
                                if (xd != xb) {
                                    ops[i]  = {mov_op, xd, xa, o0.flags, 0, 0};
                                    ops[i1] = {o1.op, xd, xb, 0, 0, 0};
                                    ops[i2].op = IR_NOP;
                                    continue;
                                }
                                if (is_fp_comm(o1.op)) {
                                    ops[i]  = {mov_op, xd, xb, o0.flags, 0, 0};
                                    ops[i1] = {o1.op, xd, xa, 0, 0, 0};
                                    ops[i2].op = IR_NOP;
                                    continue;
                                }
                            }
                        }
                        // Form X1c (Commutative with RHS already in XMM0):
                        // `MOV XMM1, xa; {ADD|MUL} XMM1, XMM0; MOV XMM0, XMM1` -> `{ADD|MUL} XMM0, xa`
                        if (xa != XMM0 && xa != XMM1 &&
                            (is_sd ? is_sd_binop(o1.op) : is_ss_binop(o1.op)) &&
                            is_fp_comm(o1.op) && o1.r1 == XMM1 && o1.r2 == XMM0) {
                            int32_t i2 = next_op((uint32_t)i1, c_e);
                            if (i2 >= 0 && ops[i2].op == mov_op && ops[i2].r1 == XMM0 && ops[i2].r2 == XMM1 &&
                                xmm_reg_dead_at(XMM1, (uint32_t)i2 + 1u, c_s, c_e)) {
                                ops[i] = {o1.op, XMM0, xa, o0.flags, 0, 0};
                                ops[i1].op = IR_NOP;
                                ops[i2].op = IR_NOP;
                                continue;
                            }
                        }
                        // Form X1a / X1b / X2: `MOV XMM1, xa; MOV XMM0, xb; <OP|UCOMI> XMM1, XMM0; ...`
                        if (o1.op == mov_op && o1.r1 == XMM0 && o1.r2 != XMM0 && o1.r2 != XMM1) {
                            uint8_t xb = o1.r2;
                            int32_t i2 = next_op((uint32_t)i1, c_e);
                            if (i2 >= 0) {
                                const IrOp& o2 = ops[i2];
                                // X2: FP compare `UCOMISD/SS XMM1, XMM0` -> `UCOMISD/SS xa, xb`
                                if (o2.op == ucom_op && o2.r1 == XMM1 && o2.r2 == XMM0 &&
                                    xmm_reg_dead_at(XMM1, (uint32_t)i2 + 1u, c_s, c_e) &&
                                    xmm_reg_dead_at(XMM0, (uint32_t)i2 + 1u, c_s, c_e)) {
                                    ops[i].op = IR_NOP;
                                    ops[i1].op = IR_NOP;
                                    ops[i2].r1 = xa;
                                    ops[i2].r2 = xb;
                                    continue;
                                }
                                // X1a/X1b: `OP XMM1, XMM0; MOV XMM0, XMM1; [MOV xd, XMM0]`
                                // OR direct `OP XMM1, XMM0; MOV xd, XMM1` (when P5a already folded XMM0!)
                                if ((is_sd ? is_sd_binop(o2.op) : is_ss_binop(o2.op)) &&
                                    o2.r1 == XMM1 && o2.r2 == XMM0) {
                                    int32_t i3 = next_op((uint32_t)i2, c_e);
                                    if (i3 >= 0 && ops[i3].op == mov_op && ops[i3].r2 == XMM1) {
                                        // Direct `MOV xd, XMM1` (xd != XMM0 && xd != XMM1)
                                        if (ops[i3].r1 != XMM0 && ops[i3].r1 != XMM1 &&
                                            xa != XMM0 && xa != XMM1 &&
                                            xmm_reg_dead_at(XMM0, (uint32_t)i3 + 1u, c_s, c_e) &&
                                            xmm_reg_dead_at(XMM1, (uint32_t)i3 + 1u, c_s, c_e)) {
                                            uint8_t xd = ops[i3].r1;
                                            if (xd == xa) {
                                                ops[i] = {o2.op, xa, xb, o0.flags, 0, 0};
                                                ops[i1].op = IR_NOP; ops[i2].op = IR_NOP; ops[i3].op = IR_NOP;
                                                continue;
                                            }
                                            if (xd == xb && is_fp_comm(o2.op)) {
                                                ops[i] = {o2.op, xb, xa, o0.flags, 0, 0};
                                                ops[i1].op = IR_NOP; ops[i2].op = IR_NOP; ops[i3].op = IR_NOP;
                                                continue;
                                            }
                                            if (xd != xb) {
                                                ops[i]  = {mov_op, xd, xa, o0.flags, 0, 0};
                                                ops[i1] = {o2.op, xd, xb, 0, 0, 0};
                                                ops[i2].op = IR_NOP; ops[i3].op = IR_NOP;
                                                continue;
                                            }
                                            if (is_fp_comm(o2.op)) {
                                                ops[i]  = {mov_op, xd, xb, o0.flags, 0, 0};
                                                ops[i1] = {o2.op, xd, xa, 0, 0, 0};
                                                ops[i2].op = IR_NOP; ops[i3].op = IR_NOP;
                                                continue;
                                            }
                                        }
                                        if (ops[i3].r1 == XMM0) {
                                            // Form X1b (Horner chain, xa == XMM0): 4 ops -> 1 op `OP XMM0, xb`!
                                            if (xa == XMM0 && xmm_reg_dead_at(XMM1, (uint32_t)i3 + 1u, c_s, c_e)) {
                                                ops[i] = {o2.op, XMM0, xb, o0.flags, 0, 0};
                                                ops[i1].op = IR_NOP;
                                                ops[i2].op = IR_NOP;
                                                ops[i3].op = IR_NOP;
                                                continue;
                                            }
                                            // Form X1a (xa != XMM0 && xa != XMM1)
                                            if (xa != XMM0 && xa != XMM1) {
                                                int32_t i4 = next_op((uint32_t)i3, c_e);
                                                if (i4 >= 0 && ops[i4].op == mov_op && ops[i4].r2 == XMM0 &&
                                                    ops[i4].r1 != XMM0 && ops[i4].r1 != XMM1 &&
                                                    xmm_reg_dead_at(XMM0, (uint32_t)i4 + 1u, c_s, c_e) &&
                                                    xmm_reg_dead_at(XMM1, (uint32_t)i4 + 1u, c_s, c_e)) {
                                                    uint8_t xd = ops[i4].r1;
                                                    if (xd == xa) {
                                                        ops[i] = {o2.op, xa, xb, o0.flags, 0, 0};
                                                        ops[i1].op = IR_NOP; ops[i2].op = IR_NOP;
                                                        ops[i3].op = IR_NOP; ops[i4].op = IR_NOP;
                                                        continue;
                                                    }
                                                    if (xd == xb && is_fp_comm(o2.op)) {
                                                        ops[i] = {o2.op, xb, xa, o0.flags, 0, 0};
                                                        ops[i1].op = IR_NOP; ops[i2].op = IR_NOP;
                                                        ops[i3].op = IR_NOP; ops[i4].op = IR_NOP;
                                                        continue;
                                                    }
                                                    if (xd != xb) {
                                                        ops[i]  = {mov_op, xd, xa, o0.flags, 0, 0};
                                                        ops[i1] = {o2.op, xd, xb, 0, 0, 0};
                                                        ops[i2].op = IR_NOP; ops[i3].op = IR_NOP; ops[i4].op = IR_NOP;
                                                        continue;
                                                    }
                                                    if (is_fp_comm(o2.op)) {
                                                        ops[i]  = {mov_op, xd, xb, o0.flags, 0, 0};
                                                        ops[i1] = {o2.op, xd, xa, 0, 0, 0};
                                                        ops[i2].op = IR_NOP; ops[i3].op = IR_NOP; ops[i4].op = IR_NOP;
                                                        continue;
                                                    }
                                                }
                                                if (xmm_reg_dead_at(XMM1, (uint32_t)i3 + 1u, c_s, c_e)) {
                                                    ops[i]  = {mov_op, XMM0, xa, o0.flags, 0, 0};
                                                    ops[i1] = {o2.op, XMM0, xb, 0, 0, 0};
                                                    ops[i2].op = IR_NOP;
                                                    ops[i3].op = IR_NOP;
                                                    continue;
                                                }
                                            }
                                        }
                                    }
                                }
                                // Alternate `OP XMM0, XMM1` form (commutative)
                                if ((is_sd ? is_sd_binop(o2.op) : is_ss_binop(o2.op)) &&
                                    is_fp_comm(o2.op) && o2.r1 == XMM0 && o2.r2 == XMM1 &&
                                    xa != XMM0 && xa != XMM1 &&
                                    xmm_reg_dead_at(XMM1, (uint32_t)i2 + 1u, c_s, c_e)) {
                                    int32_t i3 = next_op((uint32_t)i2, c_e);
                                    if (i3 >= 0 && ops[i3].op == mov_op && ops[i3].r2 == XMM0 &&
                                        ops[i3].r1 == xa && xmm_reg_dead_at(XMM0, (uint32_t)i3 + 1u, c_s, c_e)) {
                                        ops[i] = {o2.op, xa, xb, o0.flags, 0, 0};
                                        ops[i1].op = IR_NOP; ops[i2].op = IR_NOP; ops[i3].op = IR_NOP;
                                        continue;
                                    }
                                    ops[i].op = IR_NOP;
                                    ops[i2].r2 = xa;
                                    continue;
                                }
                            }
                        }
                    }
                }
            }
        }
        __syncwarp();
    }

    if (d_opt_tr && lane == 0) {
        uint64_t t_end = clock64();
        uint32_t kclk = (uint32_t)((t_end - t_all) >> 10);
        if (kclk > atomicMax(&d_opt_tr->max_kclk, kclk)) {
            d_opt_tr->tu_id = d_jobs[jid].tu_id; d_opt_tr->sym_id = d_jobs[jid].sym_id; d_opt_tr->ir_len = n;
            d_opt_tr->s0_kclk = (uint32_t)((t_s1 - t_s0) >> 10);
            d_opt_tr->s1_kclk = (uint32_t)((t_s2cand - t_s1) >> 10);
            d_opt_tr->s2_setjmp_kclk = 0u;
            d_opt_tr->s2_cand_kclk = (uint32_t)((t_s2lea - t_s2cand) >> 10);
            d_opt_tr->s2_lea_kclk = (uint32_t)((t_s2rew - t_s2lea) >> 10);
            d_opt_tr->s2_rew_kclk = (uint32_t)((t_s3 - t_s2rew) >> 10);
            d_opt_tr->s3_kclk = (uint32_t)((t_end - t_s3) >> 10);
            d_opt_tr->nc = ws.n_leas;
        }
    }
}

__global__ void k_arch_d_opt_regalloc(
    const FuncJob* __restrict__ d_jobs,
    const uint32_t* __restrict__ d_sorted_job_idx,
    const TuEnv* __restrict__ d_envs,
    const char* __restrict__ d_src,
    uint32_t num_jobs,
    uint32_t* __restrict__ d_next_job,
    IrOp* __restrict__ d_ir_arena,
    IrFuncMeta* __restrict__ d_meta,
    OptTraceRec* __restrict__ d_opt_tr)
{
    __shared__ OptWarpSmem s_warps[4];
    uint32_t warp_id = threadIdx.x >> 5;
    uint32_t lane    = threadIdx.x & 31u;
    OptWarpSmem& ws  = s_warps[warp_id];
    while (true) {
        uint32_t slot = 0u;
        if (lane == 0u) slot = atomicAdd(d_next_job, 1u);
        slot = __shfl_sync(0xFFFFFFFFu, slot, 0);
        if (slot >= num_jobs) break;
        uint32_t jid = d_sorted_job_idx ? d_sorted_job_idx[slot] : slot;
        opt_regalloc_warp(jid, lane, ws, d_jobs, d_envs, d_src, d_ir_arena, d_meta, d_opt_tr);
        __syncwarp();
    }
}

} // namespace

namespace arch_d {

void launch_opt_regalloc(
    uint32_t warp_blocks,
    const FuncJob* d_jobs,
    const uint32_t* d_sorted_job_idx,
    const TuEnv* d_envs,
    const char* d_src,
    uint32_t num_jobs,
    uint32_t* d_next_job,
    IrOp* d_ir_arena,
    IrFuncMeta* d_meta,
    OptTraceRec* d_opt_tr)
{
    static std::once_flag s_attr_once;
    std::call_once(s_attr_once, []() { gpu_prefer_max_l1(k_arch_d_opt_regalloc); });
    k_arch_d_opt_regalloc<<<warp_blocks, 128>>>(
        d_jobs, d_sorted_job_idx, d_envs, d_src, num_jobs, d_next_job, d_ir_arena, d_meta, d_opt_tr);
}

} // namespace arch_d
