#pragma once
#include "common.cuh"
#include "gpu_x86_enc.cuh"

// ============================================================
// GPU AArch64 (ARM64 / AAPCS64) Fixed-Width 32-bit Machine Code Encoder
// ============================================================
// Emits standard Linux/Android AArch64 ELF64 instructions directly in CUDA __device__ code.
// Internal RelocRec::type tags (>= 100) are translated to ELF EM_AARCH64 relocs in gpu_elf.cuh.

enum Arm64RelocTag : uint8_t {
    R_ARM64_CALL26_TAG      = 101, // -> R_AARCH64_CALL26             (283)
    R_ARM64_ADR_HI21_TAG    = 102, // -> R_AARCH64_ADR_PREL_PG_HI21   (275)
    R_ARM64_ADD_LO12_TAG    = 103, // -> R_AARCH64_ADD_ABS_LO12_NC    (277)
    R_ARM64_GOT_PAGE_TAG    = 104, // -> R_AARCH64_ADR_GOT_PAGE       (311)
    R_ARM64_GOT_LO12_TAG    = 105, // -> R_AARCH64_LD64_GOT_LO12_NC   (312)
    R_ARM64_ABS64_TAG       = 106, // -> R_AARCH64_ABS64              (257)
    R_ARM64_LDST8_LO12_TAG  = 107, // -> R_AARCH64_LDST8_ABS_LO12_NC  (278)
    R_ARM64_LDST16_LO12_TAG = 108, // -> R_AARCH64_LDST16_ABS_LO12_NC (284)
    R_ARM64_LDST32_LO12_TAG = 109, // -> R_AARCH64_LDST32_ABS_LO12_NC (285)
    R_ARM64_LDST64_LO12_TAG = 110  // -> R_AARCH64_LDST64_ABS_LO12_NC (286)
};

// AArch64 register numbers
static constexpr uint8_t A64_X0  = 0;
static constexpr uint8_t A64_X1  = 1;
static constexpr uint8_t A64_X2  = 2;
static constexpr uint8_t A64_X3  = 3;
static constexpr uint8_t A64_X4  = 4;
static constexpr uint8_t A64_X5  = 5;
static constexpr uint8_t A64_X9  = 9;   // Mapped RAX (return/accumulator)
static constexpr uint8_t A64_X10 = 10;
static constexpr uint8_t A64_X11 = 11;
static constexpr uint8_t A64_X12 = 12;  // Scratch 2
static constexpr uint8_t A64_X13 = 13;  // Scratch 3
static constexpr uint8_t A64_IP0 = 16;  // Dedicated scratch 0 (X16)
static constexpr uint8_t A64_IP1 = 17;  // Dedicated scratch 1 (X17)
static constexpr uint8_t A64_FP  = 29;  // Frame pointer (RBP)
static constexpr uint8_t A64_LR  = 30;  // Link register
static constexpr uint8_t A64_SP  = 31;  // Stack pointer (in ADD/SUB imm & mem base)
static constexpr uint8_t A64_ZR  = 31;  // Zero register (in data-processing reg ops)

// Map x86-64 MIR GPR (0..15) -> AAPCS64 GPR:
//   RDI(7)->X0, RSI(6)->X1, RDX(2)->X2, RCX(1)->X3, R8(8)->X4, R9(9)->X5 (0-cost args!)
//   RAX(0)->X9 (synced with X0 at CALL/RET), R10->X10, R11->X11
//   RBX(3)->X19, R12->X20, R13->X21, R14->X22, R15->X23 (AAPCS64 callee-saved!)
//   RBP(5)->X29 (FP), RSP(4)->31 (SP)
__device__ __forceinline__ uint8_t x64_to_a64_reg(uint8_t r) {
    static const uint8_t MAP[16] = {
        9,  // RAX (0) -> X9
        3,  // RCX (1) -> X3  (arg3)
        2,  // RDX (2) -> X2  (arg2)
        19, // RBX (3) -> X19 (callee-saved)
        31, // RSP (4) -> SP
        29, // RBP (5) -> X29 (FP)
        1,  // RSI (6) -> X1  (arg1)
        0,  // RDI (7) -> X0  (arg0)
        4,  // R8  (8) -> X4  (arg4)
        5,  // R9  (9) -> X5  (arg5)
        10, // R10(10) -> X10
        11, // R11(11) -> X11
        20, // R12(12) -> X20 (callee-saved)
        21, // R13(13) -> X21 (callee-saved)
        22, // R14(14) -> X22 (callee-saved)
        23  // R15(15) -> X23 (callee-saved)
    };
    return MAP[r & 15u];
}

// Map x86-64 condition code -> AArch64 4-bit condition code
__device__ __forceinline__ uint8_t x64_cc_to_a64(uint8_t cc) {
    switch (cc & 15u) {
        case CC_E:  return 0x0; // EQ
        case CC_NE: return 0x1; // NE
        case CC_AE: return 0x2; // CS / HS (unsigned >=)
        case CC_B:  return 0x3; // CC / LO (unsigned <)
        case CC_S:  return 0x4; // MI
        case CC_NS: return 0x5; // PL
        case CC_O:  return 0x6; // VS
        case CC_NO: return 0x7; // VC
        case CC_P:  return 0x6; // VS (AArch64 FCMP sets V=1 on unordered/NaN)
        case CC_NP: return 0x7; // VC (AArch64 FCMP sets V=0 on ordered/non-NaN)
        case CC_A:  return 0x8; // HI (unsigned >)
        case CC_BE: return 0x9; // LS (unsigned <=)
        case CC_GE: return 0xA; // GE (signed >=)
        case CC_L:  return 0xB; // LT (signed <)
        case CC_G:  return 0xC; // GT (signed >)
        case CC_LE: return 0xD; // LE (signed <=)
        default:    return 0xE; // AL
    }
}

struct Arm64Asm {
    uint8_t*  buf;
    uint32_t  pos;
    uint32_t  cap;
    RelocRec* relocs;
    uint32_t  num_relocs;
    uint32_t  max_relocs;
    bool      overflow;

    __device__ __forceinline__ void emit32(uint32_t insn) {
        if (pos + 4u <= cap && buf) {
            buf[pos]     = (uint8_t)(insn & 0xFFu);
            buf[pos + 1] = (uint8_t)((insn >> 8) & 0xFFu);
            buf[pos + 2] = (uint8_t)((insn >> 16) & 0xFFu);
            buf[pos + 3] = (uint8_t)((insn >> 24) & 0xFFu);
        } else if (buf) {
            overflow = true;
        }
        pos += 4u;
    }

    __device__ __forceinline__ void patch32(uint32_t at, uint32_t insn) {
        if (at + 4u <= cap && buf) {
            buf[at]     = (uint8_t)(insn & 0xFFu);
            buf[at + 1] = (uint8_t)((insn >> 8) & 0xFFu);
            buf[at + 2] = (uint8_t)((insn >> 16) & 0xFFu);
            buf[at + 3] = (uint8_t)((insn >> 24) & 0xFFu);
        }
    }

    __device__ __forceinline__ void add_reloc(uint32_t off, uint32_t target_id, int32_t addend, uint8_t type, uint8_t tkind) {
        if (num_relocs < max_relocs && relocs) {
            relocs[num_relocs] = {off, target_id, addend, type, tkind, 0, 0};
        } else if (relocs) {
            overflow = true;
        }
        num_relocs++;
    }

    // ---- Basic Control & Hints ----
    __device__ __forceinline__ void nop() { emit32(0xD503201Fu); }
    __device__ __forceinline__ void brk(uint16_t imm = 0) { emit32(0xD4200000u | ((uint32_t)imm << 5)); }
    __device__ __forceinline__ void ret(uint8_t rn = A64_LR) { emit32(0xD65F0000u | ((uint32_t)(rn & 31u) << 5)); }
    __device__ __forceinline__ void blr(uint8_t rn) { emit32(0xD63F0000u | ((uint32_t)(rn & 31u) << 5)); }
    __device__ __forceinline__ void b_imm26(int32_t byte_off) {
        uint32_t imm26 = ((uint32_t)(byte_off >> 2)) & 0x03FFFFFFu;
        emit32(0x14000000u | imm26);
    }
    __device__ __forceinline__ void bl_sym(uint32_t sym_id) {
        add_reloc(pos, sym_id, 0, R_ARM64_CALL26_TAG, REL_SYM);
        emit32(0x94000000u);
    }
    __device__ __forceinline__ void b_cond(uint8_t cond, int32_t byte_off) {
        uint32_t imm19 = ((uint32_t)(byte_off >> 2)) & 0x7FFFFu;
        emit32(0x54000000u | (imm19 << 5) | (cond & 15u));
    }
    __device__ __forceinline__ void cbz(bool sf, uint8_t rt, int32_t byte_off) {
        uint32_t imm19 = ((uint32_t)(byte_off >> 2)) & 0x7FFFFu;
        emit32((sf ? 0xB4000000u : 0x34000000u) | (imm19 << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void cbnz(bool sf, uint8_t rt, int32_t byte_off) {
        uint32_t imm19 = ((uint32_t)(byte_off >> 2)) & 0x7FFFFu;
        emit32((sf ? 0xB5000000u : 0x35000000u) | (imm19 << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void tbz(uint8_t rt, uint8_t bit, int32_t byte_off) {
        uint32_t b5 = ((uint32_t)bit >> 5) & 1u;
        uint32_t b40 = (uint32_t)bit & 31u;
        uint32_t imm14 = ((uint32_t)(byte_off >> 2)) & 0x3FFFu;
        emit32((b5 << 31) | 0x36000000u | (b40 << 19) | (imm14 << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void tbnz(uint8_t rt, uint8_t bit, int32_t byte_off) {
        uint32_t b5 = ((uint32_t)bit >> 5) & 1u;
        uint32_t b40 = (uint32_t)bit & 31u;
        uint32_t imm14 = ((uint32_t)(byte_off >> 2)) & 0x3FFFu;
        emit32((b5 << 31) | 0x37000000u | (b40 << 19) | (imm14 << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void csel(bool sf, uint8_t rd, uint8_t rn, uint8_t rm, uint8_t cond) {
        emit32((sf ? 0x9A800000u : 0x1A800000u) | ((uint32_t)(rm & 31u) << 16) |
               ((uint32_t)(cond & 15u) << 12) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void csinc(bool sf, uint8_t rd, uint8_t rn, uint8_t rm, uint8_t cond) {
        emit32((sf ? 0x9A800400u : 0x1A800400u) | ((uint32_t)(rm & 31u) << 16) |
               ((uint32_t)(cond & 15u) << 12) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void csinv(bool sf, uint8_t rd, uint8_t rn, uint8_t rm, uint8_t cond) {
        emit32((sf ? 0xDA800000u : 0x5A800000u) | ((uint32_t)(rm & 31u) << 16) |
               ((uint32_t)(cond & 15u) << 12) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void csneg(bool sf, uint8_t rd, uint8_t rn, uint8_t rm, uint8_t cond) {
        emit32((sf ? 0xDA800400u : 0x5A800400u) | ((uint32_t)(rm & 31u) << 16) |
               ((uint32_t)(cond & 15u) << 12) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void br(uint8_t rn) { emit32(0xD61F0000u | ((uint32_t)(rn & 31u) << 5)); }
    __device__ __forceinline__ void adr(uint8_t rd, int32_t byte_off) {
        uint32_t imm = (uint32_t)byte_off;
        uint32_t immlo = imm & 3u;
        uint32_t immhi = (imm >> 2) & 0x7FFFFu;
        emit32(0x10000000u | (immlo << 29) | (immhi << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void ldrsw_reg_lsl2(uint8_t rt, uint8_t rn, uint8_t rm) {
        emit32(0xB8A07800u | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
    }
    // Wave 9D: [Xn, Wm, SXTW] register-offset loads (option=110=SXTW, S=0)
    __device__ __forceinline__ void ldrb_reg_sxtw(uint8_t rt, uint8_t rn, uint8_t rm) {
        emit32(0x3860C800u | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void ldrh_reg_sxtw(uint8_t rt, uint8_t rn, uint8_t rm) {
        emit32(0x7860C800u | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void ldr32_reg_sxtw(uint8_t rt, uint8_t rn, uint8_t rm) {
        emit32(0xB860C800u | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void ldr64_reg_sxtw(uint8_t rt, uint8_t rn, uint8_t rm) {
        emit32(0xF860C800u | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void ldrsw_reg_sxtw(uint8_t rt, uint8_t rn, uint8_t rm) {
        emit32(0xB8A0C800u | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void patch_b(uint32_t at, uint32_t target_byte) {
        int32_t diff = (int32_t)target_byte - (int32_t)at;
        uint32_t imm26 = ((uint32_t)(diff >> 2)) & 0x03FFFFFFu;
        patch32(at, 0x14000000u | imm26);
    }
    __device__ __forceinline__ void patch_b_cond(uint32_t at, uint8_t cond, uint32_t target_byte) {
        int32_t diff = (int32_t)target_byte - (int32_t)at;
        uint32_t imm19 = ((uint32_t)(diff >> 2)) & 0x7FFFFu;
        patch32(at, 0x54000000u | (imm19 << 5) | (cond & 15u));
    }
    __device__ __forceinline__ void patch_cbz_cbnz(uint32_t at, uint32_t target_byte) {
        if (!buf || at + 4u > cap) return;
        uint32_t insn = (uint32_t)buf[at] | ((uint32_t)buf[at + 1u] << 8) |
                        ((uint32_t)buf[at + 2u] << 16) | ((uint32_t)buf[at + 3u] << 24);
        int32_t diff = (int32_t)target_byte - (int32_t)at;
        if ((insn & 0x7E000000u) == 0x36000000u) {
            uint32_t imm14 = ((uint32_t)(diff >> 2)) & 0x3FFFu;
            patch32(at, (insn & ~0x0007FFE0u) | (imm14 << 5));
        } else {
            uint32_t imm19 = ((uint32_t)(diff >> 2)) & 0x7FFFFu;
            patch32(at, (insn & ~0x00FFFFE0u) | (imm19 << 5));
        }
    }

    // ---- Moves & Immediates ----
    __device__ __forceinline__ void movz(bool sf, uint8_t rd, uint16_t imm16, uint8_t hw = 0) {
        emit32((sf ? 0xD2800000u : 0x52800000u) | ((uint32_t)(hw & 3u) << 21) | ((uint32_t)imm16 << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void movn(bool sf, uint8_t rd, uint16_t imm16, uint8_t hw = 0) {
        emit32((sf ? 0x92800000u : 0x12800000u) | ((uint32_t)(hw & 3u) << 21) | ((uint32_t)imm16 << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void movk(bool sf, uint8_t rd, uint16_t imm16, uint8_t hw) {
        emit32((sf ? 0xF2800000u : 0x72800000u) | ((uint32_t)(hw & 3u) << 21) | ((uint32_t)imm16 << 5) | (rd & 31u));
    }

    __device__ __noinline__ void mov_imm64(uint8_t rd, uint64_t val) {
        if (val == 0) { movz(true, rd, 0, 0); return; }
        int z_chunks = 0, f_chunks = 0;
        for (int i = 0; i < 4; i++) {
            uint16_t c = (uint16_t)((val >> (i * 16)) & 0xFFFFu);
            if (c == 0) z_chunks++;
            if (c == 0xFFFFu) f_chunks++;
        }
        if (f_chunks > z_chunks) {
            bool first = true;
            for (int i = 0; i < 4; i++) {
                uint16_t c = (uint16_t)((val >> (i * 16)) & 0xFFFFu);
                if (c != 0xFFFFu || (i == 3 && first)) {
                    if (first) { movn(true, rd, (uint16_t)(~c), (uint8_t)i); first = false; }
                    else       { movk(true, rd, c, (uint8_t)i); }
                }
            }
        } else {
            bool first = true;
            for (int i = 0; i < 4; i++) {
                uint16_t c = (uint16_t)((val >> (i * 16)) & 0xFFFFu);
                if (c != 0 || (i == 3 && first)) {
                    if (first) { movz(true, rd, c, (uint8_t)i); first = false; }
                    else       { movk(true, rd, c, (uint8_t)i); }
                }
            }
        }
    }

    __device__ __noinline__ void mov_imm32(uint8_t rd, uint32_t val) {
        uint16_t lo = (uint16_t)(val & 0xFFFFu);
        uint16_t hi = (uint16_t)(val >> 16);
        if (hi == 0) {
            movz(false, rd, lo, 0);
        } else if (hi == 0xFFFFu) {
            movn(false, rd, (uint16_t)(~lo), 0);
        } else {
            movz(false, rd, lo, 0);
            movk(false, rd, hi, 1);
        }
    }

    // Handles SP (reg 31) safely via ADD #0!
    __device__ __forceinline__ void mov_rr(bool sf, uint8_t rd, uint8_t rm) {
        if (rd == rm && sf) return;
        if (sf && (rd == A64_SP || rm == A64_SP)) {
            add_imm(true, rd, rm, 0);
        } else {
            emit32((sf ? 0xAA0003E0u : 0x2A0003E0u) | ((uint32_t)(rm & 31u) << 16) | (rd & 31u));
        }
    }

    // ---- Arithmetic & Logic (Register) ----
    __device__ __forceinline__ void add_rr(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0x8B000000u : 0x0B000000u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void adds_rr(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0xAB000000u : 0x2B000000u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void smulh(uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32(0x9B407C00u | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void sub_rr(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0xCB000000u : 0x4B000000u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void subs_rr(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0xEB000000u : 0x6B000000u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    // Wave 23: SUBS (extended register) 32-bit: opt=0 UXTB, 1 UXTH, 4 SXTB, 5 SXTH (rd=A64_ZR -> CMP Wn, Wm, <ext>)
    __device__ __forceinline__ void subs_ext32(uint8_t rd, uint8_t rn, uint8_t rm, uint8_t opt) {
        emit32(0x6B200000u | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(opt & 7u) << 13) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void and_rr(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0x8A000000u : 0x0A000000u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void ands_rr(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0xEA000000u : 0x6A000000u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void orr_rr(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0xAA000000u : 0x2A000000u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void eor_rr(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0xCA000000u : 0x4A000000u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    // Wave 39: Shifted-register ALU (sht: 0=LSL, 1=LSR, 2=ASR; imm6: 0..63 if sf, 0..31 if !sf)
    __device__ __forceinline__ void add_rr_sh(bool sf, uint8_t rd, uint8_t rn, uint8_t rm, uint8_t sht, uint8_t imm6) {
        emit32((sf ? 0x8B000000u : 0x0B000000u) | ((uint32_t)(sht & 3u) << 22) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(imm6 & 63u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void sub_rr_sh(bool sf, uint8_t rd, uint8_t rn, uint8_t rm, uint8_t sht, uint8_t imm6) {
        emit32((sf ? 0xCB000000u : 0x4B000000u) | ((uint32_t)(sht & 3u) << 22) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(imm6 & 63u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void and_rr_sh(bool sf, uint8_t rd, uint8_t rn, uint8_t rm, uint8_t sht, uint8_t imm6) {
        emit32((sf ? 0x8A000000u : 0x0A000000u) | ((uint32_t)(sht & 3u) << 22) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(imm6 & 63u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void orr_rr_sh(bool sf, uint8_t rd, uint8_t rn, uint8_t rm, uint8_t sht, uint8_t imm6) {
        emit32((sf ? 0xAA000000u : 0x2A000000u) | ((uint32_t)(sht & 3u) << 22) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(imm6 & 63u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void eor_rr_sh(bool sf, uint8_t rd, uint8_t rn, uint8_t rm, uint8_t sht, uint8_t imm6) {
        emit32((sf ? 0xCA000000u : 0x4A000000u) | ((uint32_t)(sht & 3u) << 22) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(imm6 & 63u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void mvn_rr(bool sf, uint8_t rd, uint8_t rm) {
        emit32((sf ? 0xAA2003E0u : 0x2A2003E0u) | ((uint32_t)(rm & 31u) << 16) | (rd & 31u));
    }

    // ---- Add/Sub Immediate (12-bit, optionally shifted by 12) ----
    __device__ __forceinline__ void add_imm(bool sf, uint8_t rd, uint8_t rn, uint32_t imm12, bool shift12 = false) {
        emit32((sf ? 0x91000000u : 0x11000000u) | (shift12 ? (1u << 22) : 0u) | ((imm12 & 0xFFFu) << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void sub_imm(bool sf, uint8_t rd, uint8_t rn, uint32_t imm12, bool shift12 = false) {
        emit32((sf ? 0xD1000000u : 0x51000000u) | (shift12 ? (1u << 22) : 0u) | ((imm12 & 0xFFFu) << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void subs_imm(bool sf, uint8_t rd, uint8_t rn, uint32_t imm12, bool shift12 = false) {
        emit32((sf ? 0xF1000000u : 0x71000000u) | (shift12 ? (1u << 22) : 0u) | ((imm12 & 0xFFFu) << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    // Wave 46: Conditional Compare (register & 5-bit unsigned immediate)
    __device__ __forceinline__ void ccmp_rr(bool sf, uint8_t rn, uint8_t rm, uint8_t nzcv, uint8_t cond) {
        emit32((sf ? 0xFA400000u : 0x7A400000u) | ((uint32_t)(rm & 31u) << 16) |
               ((uint32_t)(cond & 15u) << 12) | ((uint32_t)(rn & 31u) << 5) | (nzcv & 15u));
    }
    __device__ __forceinline__ void ccmp_imm(bool sf, uint8_t rn, uint8_t imm5, uint8_t nzcv, uint8_t cond) {
        emit32((sf ? 0xFA400800u : 0x7A400800u) | ((uint32_t)(imm5 & 31u) << 16) |
               ((uint32_t)(cond & 15u) << 12) | ((uint32_t)(rn & 31u) << 5) | (nzcv & 15u));
    }
    __device__ __forceinline__ void ccmn_rr(bool sf, uint8_t rn, uint8_t rm, uint8_t nzcv, uint8_t cond) {
        emit32((sf ? 0xBA400000u : 0x3A400000u) | ((uint32_t)(rm & 31u) << 16) |
               ((uint32_t)(cond & 15u) << 12) | ((uint32_t)(rn & 31u) << 5) | (nzcv & 15u));
    }
    __device__ __forceinline__ void ccmn_imm(bool sf, uint8_t rn, uint8_t imm5, uint8_t nzcv, uint8_t cond) {
        emit32((sf ? 0xBA400800u : 0x3A400800u) | ((uint32_t)(imm5 & 31u) << 16) |
               ((uint32_t)(cond & 15u) << 12) | ((uint32_t)(rn & 31u) << 5) | (nzcv & 15u));
    }

    __device__ __forceinline__ void adds_imm(bool sf, uint8_t rd, uint8_t rn, uint32_t imm12, bool shift12 = false) {
        emit32((sf ? 0xB1000000u : 0x31000000u) | (shift12 ? (1u << 22) : 0u) | ((imm12 & 0xFFFu) << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }

    // Add arbitrary signed 32-bit immediate to rn -> rd (SP-safe!)
    __device__ __noinline__ void add_any_imm(bool sf, uint8_t rd, uint8_t rn, int32_t simm) {
        if (simm == 0) {
            if (rd != rn || !sf) mov_rr(sf, rd, rn);
            return;
        }
        if (simm > 0 && simm < 4096) {
            add_imm(sf, rd, rn, (uint32_t)simm);
            return;
        }
        if (simm < 0 && simm > -4096) {
            sub_imm(sf, rd, rn, (uint32_t)(-simm));
            return;
        }
        if (simm > 0 && (simm & 0xFFF) == 0 && (simm >> 12) < 4096) {
            add_imm(sf, rd, rn, (uint32_t)(simm >> 12), true);
            return;
        }
        if (simm < 0 && ((-simm) & 0xFFF) == 0 && ((-simm) >> 12) < 4096) {
            sub_imm(sf, rd, rn, (uint32_t)((-simm) >> 12), true);
            return;
        }
        // Fallback via IP0 (X16)
        if (sf) mov_imm64(A64_IP0, (uint64_t)(int64_t)simm);
        else    mov_imm32(A64_IP0, (uint32_t)simm);
        if (sf && (rd == A64_SP || rn == A64_SP)) {
            // ADD (extended register) UXTX supports SP
            emit32(0x8B206000u | ((uint32_t)A64_IP0 << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
        } else {
            add_rr(sf, rd, rn, A64_IP0);
        }
    }

    // ---- Multiply, Divide, Shifts, Extensions, Bitops ----
    __device__ __forceinline__ void mul(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0x9B007C00u : 0x1B007C00u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void madd(bool sf, uint8_t rd, uint8_t rn, uint8_t rm, uint8_t ra) {
        emit32((sf ? 0x9B000000u : 0x1B000000u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(ra & 31u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void msub(bool sf, uint8_t rd, uint8_t rn, uint8_t rm, uint8_t ra) {
        emit32((sf ? 0x9B008000u : 0x1B008000u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(ra & 31u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void umulh(uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32(0x9BC07C00u | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void sdiv(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0x9AC00C00u : 0x1AC00C00u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void udiv(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0x9AC00800u : 0x1AC00800u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void lslv(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0x9AC02000u : 0x1AC02000u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void lsrv(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0x9AC02400u : 0x1AC02400u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void asrv(bool sf, uint8_t rd, uint8_t rn, uint8_t rm) {
        emit32((sf ? 0x9AC02800u : 0x1AC02800u) | ((uint32_t)(rm & 31u) << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void lsl_imm64(uint8_t rd, uint8_t rn, uint8_t sh) {
        sh &= 63u;
        if (sh == 0) { if (rd != rn) mov_rr(true, rd, rn); return; }
        uint32_t immr = (64u - sh) & 63u;
        uint32_t imms = 63u - sh;
        emit32(0xD3400000u | (immr << 16) | (imms << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void lsr_imm64(uint8_t rd, uint8_t rn, uint8_t sh) {
        sh &= 63u;
        if (sh == 0) { if (rd != rn) mov_rr(true, rd, rn); return; }
        emit32(0xD340FC00u | ((uint32_t)sh << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void lsl_imm32(uint8_t rd, uint8_t rn, uint8_t sh) {
        sh &= 31u;
        if (sh == 0) { mov_rr(false, rd, rn); return; }
        uint32_t immr = (32u - sh) & 31u;
        uint32_t imms = 31u - sh;
        emit32(0x53000000u | (immr << 16) | (imms << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void lsr_imm32(uint8_t rd, uint8_t rn, uint8_t sh) {
        sh &= 31u;
        if (sh == 0) { mov_rr(false, rd, rn); return; }
        emit32(0x53007C00u | ((uint32_t)sh << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void asr_imm64(uint8_t rd, uint8_t rn, uint8_t sh) {
        sh &= 63u;
        if (sh == 0) { if (rd != rn) mov_rr(true, rd, rn); return; }
        emit32(0x9340FC00u | ((uint32_t)sh << 16) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void sxtb64(uint8_t rd, uint8_t rn) { emit32(0x93401C00u | ((uint32_t)(rn & 31u) << 5) | (rd & 31u)); }
    __device__ __forceinline__ void uxtb32(uint8_t rd, uint8_t rn) { emit32(0x53001C00u | ((uint32_t)(rn & 31u) << 5) | (rd & 31u)); }
    __device__ __forceinline__ void sxth64(uint8_t rd, uint8_t rn) { emit32(0x93403C00u | ((uint32_t)(rn & 31u) << 5) | (rd & 31u)); }
    __device__ __forceinline__ void uxth32(uint8_t rd, uint8_t rn) { emit32(0x53003C00u | ((uint32_t)(rn & 31u) << 5) | (rd & 31u)); }
    __device__ __forceinline__ void sxtw64(uint8_t rd, uint8_t rn) { emit32(0x93407C00u | ((uint32_t)(rn & 31u) << 5) | (rd & 31u)); }
    __device__ __forceinline__ void bfi64_low8(uint8_t rd, uint8_t rn)  { emit32(0xB3401C00u | ((uint32_t)(rn & 31u) << 5) | (rd & 31u)); }
    __device__ __forceinline__ void bfi64_low16(uint8_t rd, uint8_t rn) { emit32(0xB3403C00u | ((uint32_t)(rn & 31u) << 5) | (rd & 31u)); }
    __device__ __forceinline__ void bfi64_low32(uint8_t rd, uint8_t rn) { emit32(0xB3407C00u | ((uint32_t)(rn & 31u) << 5) | (rd & 31u)); }
    __device__ __forceinline__ void ubfx(bool sf, uint8_t rd, uint8_t rn, uint8_t lsb, uint8_t width) {
        uint32_t mask = sf ? 63u : 31u;
        uint32_t immr = (uint32_t)lsb & mask;
        uint32_t imms = ((uint32_t)lsb + (uint32_t)width - 1u) & mask;
        emit32((sf ? 0xD3400000u : 0x53000000u) | (immr << 16) | (imms << 10) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void rev(bool sf, uint8_t rd, uint8_t rn) {
        emit32((sf ? 0xDAC00C00u : 0x5AC00800u) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void clz(bool sf, uint8_t rd, uint8_t rn) {
        emit32((sf ? 0xDAC01000u : 0x5AC01000u) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void rbit(bool sf, uint8_t rd, uint8_t rn) {
        emit32((sf ? 0xDAC00000u : 0x5AC00000u) | ((uint32_t)(rn & 31u) << 5) | (rd & 31u));
    }
    __device__ __forceinline__ void cset(uint8_t rd, uint8_t cond) {
        // CSET Wd, cond == CSINC Wd, WZR, WZR, invert(cond)
        uint8_t inv = (cond & 15u) ^ 1u;
        emit32(0x1A9F07E0u | ((uint32_t)inv << 12) | (rd & 31u));
    }

    // ---- Pair Load/Store (Prologue/Epilogue & General LDP/STP Fusion) ----
    __device__ __forceinline__ void stp64(uint8_t rt1, uint8_t rt2, uint8_t rn, int32_t simm_bytes) {
        uint32_t imm7 = ((uint32_t)(simm_bytes >> 3)) & 0x7Fu;
        emit32(0xA9000000u | (imm7 << 15) | ((uint32_t)(rt2 & 31u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rt1 & 31u));
    }
    __device__ __forceinline__ void ldp64(uint8_t rt1, uint8_t rt2, uint8_t rn, int32_t simm_bytes) {
        uint32_t imm7 = ((uint32_t)(simm_bytes >> 3)) & 0x7Fu;
        emit32(0xA9400000u | (imm7 << 15) | ((uint32_t)(rt2 & 31u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rt1 & 31u));
    }
    __device__ __forceinline__ void stp32(uint8_t rt1, uint8_t rt2, uint8_t rn, int32_t simm_bytes) {
        uint32_t imm7 = ((uint32_t)(simm_bytes >> 2)) & 0x7Fu;
        emit32(0x29000000u | (imm7 << 15) | ((uint32_t)(rt2 & 31u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rt1 & 31u));
    }
    __device__ __forceinline__ void ldp32(uint8_t rt1, uint8_t rt2, uint8_t rn, int32_t simm_bytes) {
        uint32_t imm7 = ((uint32_t)(simm_bytes >> 2)) & 0x7Fu;
        emit32(0x29400000u | (imm7 << 15) | ((uint32_t)(rt2 & 31u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rt1 & 31u));
    }
    __device__ __forceinline__ void stp_pre(uint8_t rt1, uint8_t rt2, uint8_t rn, int32_t simm_bytes) {
        uint32_t imm7 = ((uint32_t)(simm_bytes >> 3)) & 0x7Fu;
        emit32(0xA9800000u | (imm7 << 15) | ((uint32_t)(rt2 & 31u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rt1 & 31u));
    }
    __device__ __forceinline__ void ldp_post(uint8_t rt1, uint8_t rt2, uint8_t rn, int32_t simm_bytes) {
        uint32_t imm7 = ((uint32_t)(simm_bytes >> 3)) & 0x7Fu;
        emit32(0xA8C00000u | (imm7 << 15) | ((uint32_t)(rt2 & 31u) << 10) | ((uint32_t)(rn & 31u) << 5) | (rt1 & 31u));
    }
    __device__ __forceinline__ void str_pre64(uint8_t rt, uint8_t rn, int32_t simm9) {
        uint32_t imm9 = ((uint32_t)simm9) & 0x1FFu;
        emit32(0xF8000C00u | (imm9 << 12) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void ldr_post64(uint8_t rt, uint8_t rn, int32_t simm9) {
        uint32_t imm9 = ((uint32_t)simm9) & 0x1FFu;
        emit32(0xF8400400u | (imm9 << 12) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
    }

    // ---- General Scaled / Unscaled / Arbitrary-Offset Loads & Stores ----
    // size_shift: 0=byte, 1=half, 2=word, 3=xword
    __device__ __noinline__ void emit_mem_op(uint32_t base_uimm, uint32_t base_simm9, uint8_t size_shift, uint8_t rt, uint8_t rn, int32_t disp) {
        uint32_t scale = 1u << size_shift;
        if (disp >= 0 && ((uint32_t)disp & (scale - 1u)) == 0 && ((uint32_t)disp >> size_shift) < 4096u) {
            uint32_t imm12 = (uint32_t)disp >> size_shift;
            emit32(base_uimm | (imm12 << 10) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
        } else if (disp >= -256 && disp <= 255) {
            uint32_t imm9 = ((uint32_t)disp) & 0x1FFu;
            emit32(base_simm9 | (imm9 << 12) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
        } else {
            add_any_imm(true, A64_IP1, rn, disp);
            emit32(base_uimm | ((uint32_t)A64_IP1 << 5) | (rt & 31u));
        }
    }

    __device__ __forceinline__ void ldr64(uint8_t rt, uint8_t rn, int32_t disp)   { emit_mem_op(0xF9400000u, 0xF8400000u, 3, rt, rn, disp); }
    __device__ __forceinline__ void ldr32(uint8_t rt, uint8_t rn, int32_t disp)   { emit_mem_op(0xB9400000u, 0xB8400000u, 2, rt, rn, disp); }
    __device__ __forceinline__ void ldrsw(uint8_t rt, uint8_t rn, int32_t disp)   { emit_mem_op(0xB9800000u, 0xB8800000u, 2, rt, rn, disp); }
    __device__ __forceinline__ void ldrh(uint8_t rt, uint8_t rn, int32_t disp)    { emit_mem_op(0x79400000u, 0x78400000u, 1, rt, rn, disp); }
    __device__ __forceinline__ void ldrsh64(uint8_t rt, uint8_t rn, int32_t disp) { emit_mem_op(0x79800000u, 0x78800000u, 1, rt, rn, disp); }
    __device__ __forceinline__ void ldrb(uint8_t rt, uint8_t rn, int32_t disp)    { emit_mem_op(0x39400000u, 0x38400000u, 0, rt, rn, disp); }
    __device__ __forceinline__ void ldrsb64(uint8_t rt, uint8_t rn, int32_t disp) { emit_mem_op(0x39800000u, 0x38800000u, 0, rt, rn, disp); }

    // Wave 22: Pre-indexed loads `ldr* rt, [rn, #simm9]!` (-256 <= simm9 <= 255, requires rt != rn)
    __device__ __forceinline__ void emit_ldr_pre(uint32_t unscaled_base, uint8_t rt, uint8_t rn, int32_t simm9) {
        emit32(unscaled_base | 0x00000C00u | (((uint32_t)simm9 & 0x1FFu) << 12) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void ldr64_pre(uint8_t rt, uint8_t rn, int32_t simm9)   { emit_ldr_pre(0xF8400000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldr32_pre(uint8_t rt, uint8_t rn, int32_t simm9)   { emit_ldr_pre(0xB8400000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldrsw_pre(uint8_t rt, uint8_t rn, int32_t simm9)   { emit_ldr_pre(0xB8800000u, rt, rn, simm9); }
    // Wave 26: Post-indexed loads `ldr* rt, [rn], #simm9` (-256 <= simm9 <= 255, requires rt != rn)
    __device__ __forceinline__ void emit_mem_post(uint32_t unscaled_base, uint8_t rt, uint8_t rn, int32_t simm9) {
        emit32(unscaled_base | 0x00000400u | (((uint32_t)simm9 & 0x1FFu) << 12) | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void ldr64_post(uint8_t rt, uint8_t rn, int32_t simm9)   { emit_mem_post(0xF8400000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldr32_post(uint8_t rt, uint8_t rn, int32_t simm9)   { emit_mem_post(0xB8400000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldrsw_post(uint8_t rt, uint8_t rn, int32_t simm9)   { emit_mem_post(0xB8800000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldrh_post(uint8_t rt, uint8_t rn, int32_t simm9)    { emit_mem_post(0x78400000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldrsh64_post(uint8_t rt, uint8_t rn, int32_t simm9) { emit_mem_post(0x78800000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldrb_post(uint8_t rt, uint8_t rn, int32_t simm9)    { emit_mem_post(0x38400000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldrsb64_post(uint8_t rt, uint8_t rn, int32_t simm9) { emit_mem_post(0x38800000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldrh_pre(uint8_t rt, uint8_t rn, int32_t simm9)    { emit_ldr_pre(0x78400000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldrsh64_pre(uint8_t rt, uint8_t rn, int32_t simm9) { emit_ldr_pre(0x78800000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldrb_pre(uint8_t rt, uint8_t rn, int32_t simm9)    { emit_ldr_pre(0x38400000u, rt, rn, simm9); }
    __device__ __forceinline__ void ldrsb64_pre(uint8_t rt, uint8_t rn, int32_t simm9) { emit_ldr_pre(0x38800000u, rt, rn, simm9); }

    __device__ __forceinline__ void str64(uint8_t rt, uint8_t rn, int32_t disp)   { emit_mem_op(0xF9000000u, 0xF8000000u, 3, rt, rn, disp); }
    __device__ __forceinline__ void str32(uint8_t rt, uint8_t rn, int32_t disp)   { emit_mem_op(0xB9000000u, 0xB8000000u, 2, rt, rn, disp); }
    __device__ __forceinline__ void strh(uint8_t rt, uint8_t rn, int32_t disp)    { emit_mem_op(0x79000000u, 0x78000000u, 1, rt, rn, disp); }
    __device__ __forceinline__ void strb(uint8_t rt, uint8_t rn, int32_t disp)    { emit_mem_op(0x39000000u, 0x38000000u, 0, rt, rn, disp); }
    // Wave 28: Post-indexed stores `str* rt, [rn], #simm9` (-256 <= simm9 <= 255, requires rt != rn)
    __device__ __forceinline__ void str64_post(uint8_t rt, uint8_t rn, int32_t simm9) { emit_mem_post(0xF8000000u, rt, rn, simm9); }
    __device__ __forceinline__ void str32_post(uint8_t rt, uint8_t rn, int32_t simm9) { emit_mem_post(0xB8000000u, rt, rn, simm9); }
    __device__ __forceinline__ void strh_post(uint8_t rt, uint8_t rn, int32_t simm9)  { emit_mem_post(0x78000000u, rt, rn, simm9); }
    __device__ __forceinline__ void strb_post(uint8_t rt, uint8_t rn, int32_t simm9)  { emit_mem_post(0x38000000u, rt, rn, simm9); }

    // ---- PC-Relative & GOT Addressing ----
    __device__ __forceinline__ void adrp_reloc(uint8_t rd, uint32_t tid, int32_t addend, uint8_t tkind) {
        add_reloc(pos, tid, addend, R_ARM64_ADR_HI21_TAG, tkind);
        emit32(0x90000000u | (rd & 31u)); // ADRP Xd, sym
    }
    __device__ __forceinline__ void ldst_lo12_reloc(uint32_t base_op, uint8_t rt, uint8_t rn,
                                                    uint32_t tid, int32_t addend, uint8_t tkind, uint8_t tag) {
        add_reloc(pos, tid, addend, tag, tkind);
        emit32(base_op | ((uint32_t)(rn & 31u) << 5) | (rt & 31u));
    }
    __device__ __forceinline__ void adrp_add_reloc(uint8_t rd, uint32_t tid, int32_t addend, uint8_t tkind) {
        add_reloc(pos, tid, addend, R_ARM64_ADR_HI21_TAG, tkind);
        emit32(0x90000000u | (rd & 31u)); // ADRP Xd, sym
        add_reloc(pos, tid, addend, R_ARM64_ADD_LO12_TAG, tkind);
        emit32(0x91000000u | ((uint32_t)(rd & 31u) << 5) | (rd & 31u)); // ADD Xd, Xd, :lo12:sym
    }
    __device__ __forceinline__ void adrp_got_load(uint8_t rd, uint32_t sym_id) {
        add_reloc(pos, sym_id, 0, R_ARM64_GOT_PAGE_TAG, REL_SYM);
        emit32(0x90000000u | (rd & 31u)); // ADRP Xd, :got:sym
        add_reloc(pos, sym_id, 0, R_ARM64_GOT_LO12_TAG, REL_SYM);
        emit32(0xF9400000u | ((uint32_t)(rd & 31u) << 5) | (rd & 31u)); // LDR Xd, [Xd, :got_lo12:sym]
    }

    // ---- Scalar FP (V0..V15 == D0..D15 / S0..S15) ----
    __device__ __forceinline__ void ldr_d(uint8_t vt, uint8_t rn, int32_t disp) { emit_mem_op(0xFD400000u, 0xFC400000u, 3, vt, rn, disp); }
    __device__ __forceinline__ void str_d(uint8_t vt, uint8_t rn, int32_t disp) { emit_mem_op(0xFD000000u, 0xFC000000u, 3, vt, rn, disp); }
    __device__ __forceinline__ void ldr_s(uint8_t vt, uint8_t rn, int32_t disp) { emit_mem_op(0xBD400000u, 0xBC400000u, 2, vt, rn, disp); }
    __device__ __forceinline__ void str_s(uint8_t vt, uint8_t rn, int32_t disp) { emit_mem_op(0xBD000000u, 0xBC000000u, 2, vt, rn, disp); }
    __device__ __forceinline__ void fmov_dd(uint8_t vd, uint8_t vn) { emit32(0x1E604000u | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fmov_ss(uint8_t vd, uint8_t vn) { emit32(0x1E204000u | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fmov_dx(uint8_t vd, uint8_t rn) { emit32(0x9E670000u | ((uint32_t)(rn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fmov_xd(uint8_t rd, uint8_t vn) { emit32(0x9E660000u | ((uint32_t)(vn & 31u) << 5) | (rd & 31u)); }
    __device__ __forceinline__ void fmov_sw(uint8_t vd, uint8_t rn) { emit32(0x1E270000u | ((uint32_t)(rn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fmov_ws(uint8_t rd, uint8_t vn) { emit32(0x1E260000u | ((uint32_t)(vn & 31u) << 5) | (rd & 31u)); }
    __device__ __forceinline__ void fadd_d(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x1E602800u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fsub_d(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x1E603800u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fmul_d(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x1E600800u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fdiv_d(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x1E601800u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fadd_s(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x1E202800u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fsub_s(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x1E203800u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fmul_s(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x1E200800u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fdiv_s(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x1E201800u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fcmp_d(uint8_t vn, uint8_t vm) { emit32(0x1E602000u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5)); }
    __device__ __forceinline__ void fcmp_s(uint8_t vn, uint8_t vm) { emit32(0x1E202000u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5)); }
    __device__ __forceinline__ void eor_v16b(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x6E201C00u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fcvt_ds(uint8_t vd, uint8_t vn) { emit32(0x1E22C000u | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); } // S->D
    __device__ __forceinline__ void fcvt_sd(uint8_t vd, uint8_t vn) { emit32(0x1E624000u | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); } // D->S
    __device__ __forceinline__ void scvtf_dx(uint8_t vd, uint8_t rn) { emit32(0x9E620000u | ((uint32_t)(rn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void scvtf_sx(uint8_t vd, uint8_t rn) { emit32(0x9E220000u | ((uint32_t)(rn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fcvtzs_xd(uint8_t rd, uint8_t vn) { emit32(0x9E780000u | ((uint32_t)(vn & 31u) << 5) | (rd & 31u)); }
    __device__ __forceinline__ void fcvtzs_xs(uint8_t rd, uint8_t vn) { emit32(0x9E380000u | ((uint32_t)(vn & 31u) << 5) | (rd & 31u)); }

    // ---- 128-bit NEON SIMD (Q16..Q23 caller-saved scratch for Auto-Vectorizer) ----
    __device__ __forceinline__ void ldr_q(uint8_t vt, uint8_t rn, int32_t disp) { emit_mem_op(0x3DC00000u, 0x3CC00000u, 4, vt, rn, disp); }
    __device__ __forceinline__ void str_q(uint8_t vt, uint8_t rn, int32_t disp) { emit_mem_op(0x3D800000u, 0x3C800000u, 4, vt, rn, disp); }
    __device__ __forceinline__ void ldr_q_post(uint8_t vt, uint8_t rn, int32_t simm9) { emit32(0x3CC00400u | (((uint32_t)simm9 & 0x1FFu) << 12) | ((uint32_t)(rn & 31u) << 5) | (vt & 31u)); }
    __device__ __forceinline__ void str_q_post(uint8_t vt, uint8_t rn, int32_t simm9) { emit32(0x3C800400u | (((uint32_t)simm9 & 0x1FFu) << 12) | ((uint32_t)(rn & 31u) << 5) | (vt & 31u)); }
    __device__ __forceinline__ void dup_v16b(uint8_t vd, uint8_t rn) { emit32(0x4E010C00u | ((uint32_t)(rn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void dup_v4s(uint8_t vd, uint8_t rn)  { emit32(0x4E040C00u | ((uint32_t)(rn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void add_v16b(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x4E208400u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void sub_v16b(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x6E208400u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void add_v4s(uint8_t vd, uint8_t vn, uint8_t vm)  { emit32(0x4EA08400u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void sub_v4s(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x6EA08400u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void mul_v4s(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x4EA09C00u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void and_v16b(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x4E201C00u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void orr_v16b(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x4EA01C00u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fadd_v4s(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x4E20D400u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fsub_v4s(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x4EA0D400u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fmul_v4s(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x6E20DC00u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fadd_v2d(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x4E60D400u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fsub_v2d(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x4EE0D400u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void fmul_v2d(uint8_t vd, uint8_t vn, uint8_t vm) { emit32(0x6E60DC00u | ((uint32_t)(vm & 31u) << 16) | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void addv_s_v4s(uint8_t vd, uint8_t vn) { emit32(0x4EB1B800u | ((uint32_t)(vn & 31u) << 5) | (vd & 31u)); }
    __device__ __forceinline__ void umov_ws0(uint8_t rd, uint8_t vn)   { emit32(0x0E043C00u | ((uint32_t)(vn & 31u) << 5) | (rd & 31u)); }
};
