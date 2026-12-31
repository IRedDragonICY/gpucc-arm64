#include "backend/ir/ir_passes.hpp"
#include "core/dev_utils.cuh"
#include <mutex>

namespace {

struct OptWarpSmem {
    int32_t  ht_disp[256];     // 0 = empty, <0 = negative rbp disp
    uint32_t ht_state[256];    // top 8 bits = kind (0/1/2/3/4/255), low 24 bits = uses
    int32_t  ht_lea_span[256]; // >0 = max LEA span seen at this disp
    uint32_t ht_span[256];     // max byte access width (1/2/4/8) seen at this disp
    uint32_t loop_bits[64];    // 1 bit per 64 IR ops (covers up to 131,072 ops)
    int32_t  lea_disp[128];
    int32_t  lea_span[128];
    uint32_t n_leas;
    uint32_t lea_ovf;
    uint32_t ht_count;
    uint32_t ht_ovf;
};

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

    uint64_t t_s0 = (d_opt_tr && lane == 0) ? clock64() : 0ULL;
    ws.loop_bits[lane]      = 0u;
    ws.loop_bits[lane + 32] = 0u;
    for (uint32_t s = lane; s < 256u; s += 32u) {
        ws.ht_disp[s]     = 0;
        ws.ht_state[s]    = 0u;
        ws.ht_lea_span[s] = 0;
        ws.ht_span[s]     = 0u;
    }
    if (lane == 0) { ws.n_leas = 0u; ws.lea_ovf = 0u; ws.ht_count = 0u; ws.ht_ovf = 0u; }

    // Step 0a (32-lane coalesced): clear flags, detect inline-asm/barrier AND setjmp
    constexpr uint64_t H_SETJMP    = fnv1a_cstr("setjmp");
    constexpr uint64_t H__SETJMP   = fnv1a_cstr("_setjmp");
    constexpr uint64_t H_SIGSETJMP = fnv1a_cstr("__sigsetjmp");
    uint32_t my_asm = 0u, my_sj = 0u;
    uint32_t nsyms = env.num_syms;
    for (uint32_t i = lane; i < n; i += 32u) {
        uint8_t op = ops[i].op;
        ops[i].flags &= 0x30u; // preserve segment prefix bits (4..5)
        if (op == IR_INLINE_ASM || op == IR_ASM_BARRIER || op == IR_RAW_BYTES) my_asm = 1u;
        else if ((op == IR_LEA && ops[i].r2 == 255u) || (op == IR_CALL_R64 && ops[i].r2 == 1u)) my_sj = 1u;
        else if (op == IR_CALL_SYM) {
            uint32_t sid = (uint32_t)ops[i].imm;
            if (sid < nsyms) {
                uint64_t nh = env.syms[sid].name_hash;
                if (nh == H_SETJMP || nh == H__SETJMP || nh == H_SIGSETJMP) my_sj = 1u;
            }
        }
    }
    bool has_asm    = (__any_sync(0xFFFFFFFFu, my_asm) != 0);
    bool has_setjmp = (__any_sync(0xFFFFFFFFu, my_sj) != 0);
    __syncwarp();

    // Step 0b (32-lane coalesced): mark branch targets (bit 0) & loop-bucket bitmask in SMEM
    for (uint32_t i = lane; i < n; i += 32u) {
        uint8_t op = ops[i].op;
        if (op == IR_JMP || op == IR_JCC) {
            uint32_t tgt = (uint32_t)ops[i].imm;
            if (tgt < n) ops[tgt].flags |= 1u;
            if (!has_asm && !has_setjmp && tgt < i && i - tgt <= 2048u) {
                uint32_t b0 = tgt >> 6;
                uint32_t b1 = i >> 6;
                if (b1 >= 2048u) b1 = 2047u;
                for (uint32_t b = b0; b <= b1; b++) {
                    atomicOr(&ws.loop_bits[b >> 5], 1u << (b & 31u));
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
        else if (op == IR_MOVSD_XM && o.r2 == RBP)   { req_k = 255; acc_span = 8u; }
        else if (op == IR_MOVSS_XM && o.r2 == RBP)   { req_k = 255; acc_span = 4u; }
        else if (op == IR_MOV_MR8 && o.r1 == RBP)    { req_k = 255; acc_span = 1u; }
        else if (op == IR_MOV_MR16 && o.r1 == RBP)   { req_k = 255; acc_span = 2u; }
        else if (op == IR_MOVSD_MX && o.r1 == RBP)   { req_k = 255; acc_span = 8u; }
        else if (op == IR_MOVSS_MX && o.r1 == RBP)   { req_k = 255; acc_span = 4u; }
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
        uint32_t b = i >> 6;
        uint32_t w = (b < 2048u && (ws.loop_bits[b >> 5] & (1u << (b & 31u)))) ? 8u : 1u;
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
            uint32_t new_u = (new_k == 255u) ? 0u : ((cur_u + w > 65000u) ? 65000u : (cur_u + w));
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
    // Step 2C (32-lane warp reduction): Pick top 5 hottest eligible locals -> RBX, R12, R13, R14, R15
    static const uint8_t CALLEE_REGS[5] = {RBX, R12, R13, R14, R15};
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
    // Step 3 (32-lane L1-tiled chunk-parallel): Post-RegAlloc Peephole Pass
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
