#pragma once
#include "core/c_types.hpp"
#include "core/elf_format.hpp"
#include "core/x86_defs.hpp"
#include <cstdint>
#include <deque>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace host_mini_asm {

struct MiniElfSec {
    std::string name;
    uint32_t sh_type = elf64::SHT_PROGBITS;
    uint64_t sh_flags = 0;
    uint64_t sh_addralign = 1;
    std::vector<uint8_t> data;
    struct PendingReloc {
        uint64_t offset;
        int32_t  sym_idx; // >= 0: user sym index; < 0: section sym = -(sym_idx + 1)
        uint32_t rtype;
        int64_t  addend;
    };
    std::vector<PendingReloc> relocs;
};

struct MiniElfSym {
    std::string name;
    uint8_t  bind = elf64::STB_GLOBAL;
    uint8_t  type = 0;
    uint16_t sec_idx = 0;
    uint64_t value = 0;
    uint64_t size = 0;
};

struct MiniElfBuilder {
    std::deque<MiniElfSec> secs;
    std::unordered_map<std::string, uint32_t> sec_map;
    std::vector<MiniElfSym> syms;
    std::unordered_map<std::string, int32_t> sym_map;

    MiniElfBuilder();
    uint32_t get_or_add_sec(std::string_view name, uint64_t flags, uint64_t align);
    int32_t  intern_sym(std::string_view name);
    int32_t  define_func_sym(std::string_view name, uint8_t linkage, uint8_t is_weak,
                             uint32_t sec_idx, uint64_t val, uint64_t sz);
    int32_t  define_label_sym(std::string_view name, uint32_t sec_idx, uint64_t val);
    bool     define_alias(std::string_view name, std::string_view tgt, uint8_t linkage, uint8_t is_weak);
    void     emit_elf(std::vector<uint8_t>& out) const;

    static inline void pad_vec(std::vector<uint8_t>& v, size_t al, uint8_t fill = 0) {
        if (al <= 1) return;
        size_t rem = v.size() & (al - 1);
        if (rem) v.insert(v.end(), al - rem, fill);
    }
};

struct HostX64Enc : X64EncoderBase<HostX64Enc> {
    std::vector<uint8_t>& buf;
    std::vector<MiniElfSec::PendingReloc>& relocs;

    HostX64Enc(std::vector<uint8_t>& b, std::vector<MiniElfSec::PendingReloc>& r)
        : buf(b), relocs(r) {}

    inline uint32_t pos() const { return (uint32_t)buf.size(); }
    inline void emit8(uint8_t b) { buf.push_back(b); }
    inline void patch32(uint32_t at, uint32_t v) {
        buf[at]     = (uint8_t)(v & 0xFF);
        buf[at + 1] = (uint8_t)((v >> 8) & 0xFF);
        buf[at + 2] = (uint8_t)((v >> 16) & 0xFF);
        buf[at + 3] = (uint8_t)((v >> 24) & 0xFF);
    }
    inline void add_reloc(uint64_t off, int32_t sym_idx, uint32_t rtype, int64_t addend) {
        relocs.push_back({off, sym_idx, rtype, addend});
    }
    inline void lea_rip_reloc(uint8_t d, int32_t sym_idx, int64_t addend) {
        rex(true, d, 0, 0); emit8(0x8D); modrm(0, d, 5);
        add_reloc(pos(), sym_idx, R_X86_64_PC32, addend - 4);
        emit32(0);
    }
    inline void mov_rip_got(uint8_t d, int32_t sym_idx) {
        rex(true, d, 0, 0); emit8(0x8B); modrm(0, d, 5);
        add_reloc(pos(), sym_idx, R_X86_64_GOTPCREL, -4);
        emit32(0);
    }
    inline void mov_sym_32s(uint8_t d, int32_t sym_idx) {
        rex(true, 0, 0, d); emit8(0xC7); modrm(3, 0, d);
        add_reloc(pos(), sym_idx, R_X86_64_32S, 0);
        emit32(0);
    }
    inline void jmp_rel32() { emit8(0xE9); emit32(0); }
    inline void jcc_rel32(uint8_t cc) { emit8(0x0F); emit8((uint8_t)(0x80 + cc)); emit32(0); }
    inline void call_sym(int32_t sym_idx) {
        emit8(0xE8);
        add_reloc(pos(), sym_idx, R_X86_64_PLT32, -4);
        emit32(0);
    }
};

struct MiniFuncAsmCtx {
    struct CLabelDef {
        uint32_t sec_idx;
        uint32_t offset;
    };
    struct CLabelFixup {
        uint32_t fix_sec;
        uint32_t fix_off;
        std::string label;
        int64_t addend;
        uint32_t rtype;
    };
    std::unordered_map<std::string, CLabelDef> clabels;
    std::vector<CLabelFixup> fixups;

    void clear() { clabels.clear(); fixups.clear(); }
    void define_clabel(const std::string& name, uint32_t sec_idx, uint32_t offset) {
        clabels[name] = {sec_idx, offset};
    }
    bool resolve_all(MiniElfBuilder& elf);
};

} // namespace host_mini_asm
