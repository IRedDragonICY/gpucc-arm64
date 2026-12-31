#pragma once
#include "host/asm/mini_elf_builder.hpp"
#include <cstdint>
#include <string_view>
#include <vector>

namespace host_mini_asm::detail {

inline std::string_view trim_sv(std::string_view s) {
    while (!s.empty() && (s.front() == ' ' || s.front() == '\t' || s.front() == '\r' || s.front() == '\n')) s.remove_prefix(1);
    while (!s.empty() && (s.back() == ' ' || s.back() == '\t' || s.back() == '\r' || s.back() == '\n')) s.remove_suffix(1);
    return s;
}

inline bool is_ident_start(char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '.' || c == '$';
}

inline bool is_ident_char(char c) {
    return is_ident_start(c) || (c >= '0' && c <= '9');
}

enum RegClass : uint8_t { RC_NONE = 0, RC_GPR, RC_GPR_HI8, RC_SEG, RC_CR, RC_DR, RC_RIP, RC_ST };

struct RegInfo {
    RegClass cls = RC_NONE;
    uint8_t  num = 0;
    uint8_t  size = 0;
};

RegInfo parse_reg(std::string_view s);

enum ValKind : uint8_t {
    VK_ABS = 0,
    VK_SEC_OFF,
    VK_SYM_OFF,
    VK_CLBL_OFF,
    VK_PCREL_SEC,
    VK_PCREL_SYM,
    VK_PCREL_CLBL
};

struct AsmVal {
    ValKind  kind = VK_ABS;
    int64_t  val = 0;
    uint32_t sec_idx = 0;
    std::string_view sym;
    bool     unresolved = false;
};

struct NumLabelLoc {
    uint32_t num;
    uint32_t stmt_idx;
    uint32_t sec_idx;
    uint32_t offset;
};

struct ExprCtx {
    uint32_t cur_stmt = 0;
    uint32_t cur_sec = 0;
    uint32_t cur_off = 0;
    bool     has_labels = false;
    const std::vector<NumLabelLoc>* nlabels = nullptr;
    const MiniFuncAsmCtx* fctx = nullptr;

    bool lookup_num_label(uint32_t num, bool forward, uint32_t& out_sec, uint32_t& out_off) const;
};

bool eval_expr(std::string_view s, const ExprCtx& ctx, AsmVal& out);

} // namespace host_mini_asm::detail
