#pragma once
#include <stdint.h>

// ============================================================
// Compact Typed Micro-Op IR (16 bytes/op) POD Definitions
// Shared between GPU IR pipeline and Host Mini-GAS assembler
// ============================================================

enum IrOpcode : uint8_t {
    IR_NOP = 0,
    IR_UD2,
    IR_RET,
    IR_LEAVE,
    IR_PUSH,
    IR_POP,
    IR_MOV_RR64,
    IR_MOV_RR32,
    IR_MOV_RI64,
    IR_MOV_RI32,
    IR_MOV_RM64,
    IR_MOV_RM32,
    IR_MOVSXD_RM,
    IR_MOVSX_RM8,
    IR_MOVZX_RM8,
    IR_MOVSX_RM16,
    IR_MOVZX_RM16,
    IR_MOV_MR64,
    IR_MOV_MR32,
    IR_MOV_MR16,
    IR_MOV_MR8,
    IR_MOVSX_RR8,
    IR_MOVZX_RR8,
    IR_MOVSX_RR16,
    IR_MOVZX_RR16,
    IR_MOVSXD_RR,
    IR_LEA,
    IR_LEA_RIP_RELOC,
    IR_MOV_RIP_GOT,
    IR_MOV_SYM_32S,
    IR_ADD_RR64, IR_SUB_RR64, IR_AND_RR64, IR_OR_RR64, IR_XOR_RR64, IR_CMP_RR64, IR_TEST_RR64,
    IR_ADD_RR32, IR_SUB_RR32, IR_AND_RR32, IR_OR_RR32, IR_XOR_RR32, IR_CMP_RR32, IR_TEST_RR32,
    IR_ADD_RI64, IR_OR_RI64,  IR_AND_RI64, IR_SUB_RI64, IR_XOR_RI64, IR_CMP_RI64,
    IR_ADD_RI32, IR_OR_RI32,  IR_AND_RI32, IR_SUB_RI32, IR_XOR_RI32, IR_CMP_RI32,
    IR_IMUL_RR64, IR_IMUL_RR32, IR_IMUL_RRI64,
    IR_CQO, IR_CDQ, IR_IDIV64, IR_DIV64, IR_MUL64, IR_IDIV32, IR_DIV32,
    IR_NEG64, IR_NOT64, IR_NEG32, IR_NOT32,
    IR_SHL_CL64, IR_SHR_CL64, IR_SAR_CL64,
    IR_SHL_CL32, IR_SHR_CL32, IR_SAR_CL32,
    IR_SHL_I64,  IR_SHR_I64,  IR_SAR_I64,
    IR_SETCC,
    IR_JMP,          // target_ir_idx in imm
    IR_JCC,          // r1 = cc, target_ir_idx in imm
    IR_CALL_SYM,     // imm = sym_id
    IR_CALL_R64,     // r1 = reg
    IR_REP_MOVSB,
    IR_REP_STOSB,
    IR_BSWAP32, IR_BSWAP64, IR_BSR32, IR_BSR64, IR_BSF32, IR_BSF64, IR_POPCNT32, IR_POPCNT64,
    // SSE2 scalar FP
    IR_MOVSD_RR, IR_MOVSS_RR,
    IR_MOVSD_XM, IR_MOVSD_MX, IR_MOVSS_XM, IR_MOVSS_MX,
    IR_MOVQ_XR,  IR_MOVQ_RX,  IR_MOVD_XR,  IR_MOVD_RX,
    IR_ADDSD, IR_SUBSD, IR_MULSD, IR_DIVSD,
    IR_ADDSS, IR_SUBSS, IR_MULSS, IR_DIVSS,
    IR_UCOMISD, IR_UCOMISS, IR_PXOR_XX,
    IR_CVTSS2SD, IR_CVTSD2SS,
    IR_CVTSI2SD64, IR_CVTSI2SS64, IR_CVTTSD2SI64, IR_CVTTSS2SI64,
    // Frame placeholder (patched with aligned frame size!)
    IR_PROLOGUE_SUB_RSP,
    // Inline assembly & symbolic C labels for asm goto
    IR_ASM_BARRIER,
    IR_INLINE_ASM,   // imm = ((uint64_t)len << 32) | off in env.asm_text
    IR_CLABEL,       // imm = ((uint64_t)len << 32) | off in ts.d_src
    IR_RAW_BYTES,    // r1 = len (1..8), imm = packed LE machine bytes (Tier-1 GPU inline asm!)
    // C11 Atomics & Thread-Local Storage
    IR_MFENCE,
    IR_XCHG_MR,         // r1 = reg, r2 = base, aux = width (1/2/4/8), imm = disp32
    IR_LOCK_XADD_MR,    // r1 = reg, r2 = base, aux = width (1/2/4/8), imm = disp32
    IR_LOCK_CMPXCHG_MR, // r1 = src_reg, r2 = base, aux = width (1/2/4/8), imm = disp32 (RAX = expected)
    IR_LEA_TLS,         // r1 = dst_reg (RAX), r2 = is_ie (0=LE TPOFF32, 1=IE GOTTPOFF), aux = addend, imm = sym_id
    // Extended -O2/-O3 x86-64 ISA (128-bit signed mul, 32-bit imm mul/shifts, rotates, cmovcc, SIB LEA)
    IR_IMUL64,          // r1 = src_reg (<16); RDX:RAX = signed RAX * reg[r1]
    IR_IMUL_RRI32,      // r1 = dst (<16), r2 = src (<16), imm = (int64_t)(int32_t)imm32
    IR_SHL_I32, IR_SHR_I32, IR_SAR_I32, // r1 = dst (<16), r2 = imm (<32)
    IR_ROL_I64, IR_ROR_I64,             // r1 = dst (<16), r2 = imm (<64)
    IR_ROL_I32, IR_ROR_I32,             // r1 = dst (<16), r2 = imm (<32)
    IR_ROL_CL64, IR_ROR_CL64,           // r1 = dst (<16)
    IR_ROL_CL32, IR_ROR_CL32,           // r1 = dst (<16)
    IR_CMOVCC64, IR_CMOVCC32,           // r1 = dst (<16), r2 = src (<16), aux = cc (<16)
    IR_LEA_SIB          // r1 = dst (<16), r2 = base (<16 or 255=none), aux = (scale_shift << 8) | idx, imm = (int64_t)(int32_t)disp32
};

struct alignas(16) IrOp {
    uint8_t  op;
    uint8_t  r1;      // dst / base / cc / tkind
    uint8_t  r2;      // src / aux
    uint8_t  flags;   // bit 0 = is_branch_target
    uint32_t aux;     // addend or secondary field
    uint64_t imm;     // imm64, disp32, target IR idx, or sym_id
};
static_assert(sizeof(IrOp) == 16, "IrOp must remain exactly 16 bytes");

struct IrFuncMeta {
    uint32_t ir_off;
    uint32_t ir_len;
    uint8_t  used_callee_mask; // bit 0=RBX, 1=R12, 2=R13, 3=R14, 4=R15
    int32_t  callee_save_base; // negative rbp offset where callee-saved regs are stored
};
