#pragma once
#include "core/dev_utils.cuh"
#include "core/x86_defs.hpp"

// ============================================================
// GPU x86-64 + SSE2 Machine Code Encoder Adapter
// Inherits all shared instruction encoding from core/x86_defs.hpp
// ============================================================

struct X64Asm : X64EncoderBase<X64Asm> {
    uint8_t*  buf;
    uint32_t  pos;
    uint32_t  cap;
    RelocRec* relocs;
    uint32_t  num_relocs;
    uint32_t  max_relocs;
    bool      overflow;

    __device__ __forceinline__ X64Asm() = default;
    __device__ __forceinline__ X64Asm(
        uint8_t* buf_, uint32_t pos_, uint32_t cap_,
        RelocRec* relocs_, uint32_t num_relocs_, uint32_t max_relocs_, bool overflow_)
        : buf(buf_), pos(pos_), cap(cap_), relocs(relocs_),
          num_relocs(num_relocs_), max_relocs(max_relocs_), overflow(overflow_) {}

    __device__ __forceinline__ void emit8(uint8_t b) {
        if (pos < cap) buf[pos] = b;
        else overflow = true;
        pos++;
    }
    __device__ __forceinline__ void patch32(uint32_t at, uint32_t v) {
        if (at + 4 <= cap) {
            buf[at]     = (uint8_t)(v & 0xFF);
            buf[at + 1] = (uint8_t)((v >> 8) & 0xFF);
            buf[at + 2] = (uint8_t)((v >> 16) & 0xFF);
            buf[at + 3] = (uint8_t)((v >> 24) & 0xFF);
        }
    }
    __device__ __forceinline__ void add_reloc(uint32_t off, uint32_t target_id, int32_t addend, uint8_t type, uint8_t tkind) {
        if (num_relocs < max_relocs) {
            relocs[num_relocs] = {off, target_id, addend, type, tkind, 0, 0};
        } else {
            overflow = true;
        }
        num_relocs++;
    }

    __device__ __forceinline__ void lea_rip_reloc(uint8_t dst, uint32_t target_id, int32_t addend, uint8_t tkind) {
        rex(true, dst, 0, 0); emit8(0x8D); modrm(0, dst, 5);
        add_reloc(pos, target_id, addend - 4, R_X86_64_PC32, tkind);
        emit32(0);
    }
    __device__ __forceinline__ void mov_rip_got(uint8_t dst, uint32_t sym_id) {
        rex(true, dst, 0, 0); emit8(0x8B); modrm(0, dst, 5);
        add_reloc(pos, sym_id, -4, R_X86_64_GOTPCREL, REL_SYM);
        emit32(0);
    }
    __device__ __forceinline__ void mov_sym_32s(uint8_t dst, uint32_t sym_id) {
        rex(true, 0, 0, dst); emit8(0xC7); modrm(3, 0, dst);
        add_reloc(pos, sym_id, 0, R_X86_64_32S, REL_SYM);
        emit32(0);
    }
    __device__ __forceinline__ uint32_t jmp_rel32(int32_t disp = 0) {
        emit8(0xE9); uint32_t at = pos; emit32((uint32_t)disp); return at;
    }
    __device__ __forceinline__ uint32_t jcc_rel32(uint8_t cc, int32_t disp = 0) {
        emit8(0x0F); emit8((uint8_t)(0x80 + cc)); uint32_t at = pos; emit32((uint32_t)disp); return at;
    }
    __device__ __forceinline__ void call_sym(uint32_t sym_id) {
        emit8(0xE8);
        add_reloc(pos, sym_id, -4, R_X86_64_PLT32, REL_SYM);
        emit32(0);
    }
};
