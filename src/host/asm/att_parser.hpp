#pragma once
#include "host/asm/att_expr.hpp"
#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace host_mini_asm::detail {

enum OpKind : uint8_t { OP_NONE = 0, OP_REG, OP_IMM, OP_MEM, OP_BRANCH };

struct AsmOperand {
    OpKind   kind = OP_NONE;
    RegInfo  reg{};
    AsmVal   imm{};
    bool     has_disp = false;
    bool     is_rip = false;
    bool     is_abs_mem = false;
    bool     is_indirect = false;
    int8_t   base = -1;
    int8_t   index = -1;
    uint8_t  scale = 1;
    uint8_t  seg_override = 0;
};

struct MiniAsOut {
    bool emit = false;
    MiniElfBuilder* elf = nullptr;
    MiniFuncAsmCtx* fctx = nullptr;
    std::vector<uint32_t> dry_sizes;
    std::vector<std::string_view> dry_names;
    std::vector<uint64_t> dry_flags;
    std::vector<uint64_t> dry_aligns;
    uint32_t cur_sec = 0;

    void init_dry(uint32_t root_sec_idx);
    uint32_t get_or_add_sec(std::string_view name, uint64_t flags, uint64_t align);
    uint32_t pos() const { return emit ? (uint32_t)elf->secs[cur_sec].data.size() : dry_sizes[cur_sec]; }
    uint64_t cur_flags() const { return emit ? elf->secs[cur_sec].sh_flags : dry_flags[cur_sec]; }
    void set_align(uint64_t al);
    void emit8(uint8_t b) { if (emit) elf->secs[cur_sec].data.push_back(b); else dry_sizes[cur_sec]++; }
    void emit16(uint16_t v) { emit8((uint8_t)(v & 0xFF)); emit8((uint8_t)(v >> 8)); }
    void emit32(uint32_t v) {
        emit8((uint8_t)(v & 0xFF)); emit8((uint8_t)((v >> 8) & 0xFF));
        emit8((uint8_t)((v >> 16) & 0xFF)); emit8((uint8_t)((v >> 24) & 0xFF));
    }
    void emit64(uint64_t v) { emit32((uint32_t)v); emit32((uint32_t)(v >> 32)); }
    void emit_fill(size_t n, uint8_t fill);
    void add_reloc_sec(uint64_t off, uint32_t target_sec, uint32_t rtype, int64_t addend);
    void add_reloc_sym(uint64_t off, std::string_view sym, uint32_t rtype, int64_t addend);
    void add_clbl_fixup(uint32_t off, std::string_view lbl, int64_t addend, uint32_t rtype);
    void rex(bool w, uint8_t r, uint8_t x, uint8_t b, bool force = false) {
        uint8_t v = 0x40 | (w ? 8 : 0) | ((r >> 3) << 2) | ((x >> 3) << 1) | (b >> 3);
        if (force || v != 0x40) emit8(v);
    }
    void modrm(uint8_t mod, uint8_t reg, uint8_t rm) { emit8((uint8_t)((mod << 6) | ((reg & 7) << 3) | (rm & 7))); }
    void sib(uint8_t sc_bits, uint8_t idx, uint8_t base) { emit8((uint8_t)((sc_bits << 6) | ((idx & 7) << 3) | (base & 7))); }
};

struct AsmStmt {
    bool is_num_label = false;
    bool is_str_label = false;
    uint32_t label_num = 0;
    std::string_view label_str;
    uint8_t prefixes = 0;
    std::string_view mn;
    std::string_view ops;
};

bool split_operands(std::string_view ops, std::vector<std::string_view>& out);
bool parse_operand(std::string_view sv, const ExprCtx& ctx, bool is_branch_mn, AsmOperand& out);
bool emit_modrm_rm(MiniAsOut& out, uint8_t reg_field, const AsmOperand& rm, int imm_after = 0);
void emit_rex_for_rm(MiniAsOut& out, uint8_t sz, uint8_t reg_field, const AsmOperand& rm,
                     bool force_if_byte_reg = false, bool is_reg_byte = false);
bool has_hi8_conflict(const AsmOperand& a, const AsmOperand& b);
bool parse_asm_statements(std::string_view raw, std::string& scratch_cleaned, std::vector<AsmStmt>& stmts);
int  parse_cc_suffix(std::string_view cc);
bool split_mn_size(std::string_view mn, std::string_view base, uint8_t& out_sz);
bool emit_directive(const AsmStmt& st, const ExprCtx& ctx, MiniAsOut& out,
                    std::vector<uint32_t>& sec_stack, bool* out_saw_skip = nullptr);

} // namespace host_mini_asm::detail
