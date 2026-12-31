#include "host/asm/att_expr.hpp"

namespace host_mini_asm::detail {

RegInfo parse_reg(std::string_view s) {
    s = trim_sv(s);
    if (s.size() < 3 || s[0] != '%') return {};
    s.remove_prefix(1);
    if (s == "rip") return {RC_RIP, 0, 8};
    if (s == "st") return {RC_ST, 0, 10};
    if (s.size() == 5 && s[0] == 's' && s[1] == 't' && s[2] == '(' && s[4] == ')' && s[3] >= '0' && s[3] <= '7')
        return {RC_ST, (uint8_t)(s[3] - '0'), 10};
    if (s == "es") return {RC_SEG, 0, 2};
    if (s == "cs") return {RC_SEG, 1, 2};
    if (s == "ss") return {RC_SEG, 2, 2};
    if (s == "ds") return {RC_SEG, 3, 2};
    if (s == "fs") return {RC_SEG, 4, 2};
    if (s == "gs") return {RC_SEG, 5, 2};
    if (s.size() == 3 && s[0] == 'c' && s[1] == 'r' && s[2] >= '0' && s[2] <= '8')
        return {RC_CR, (uint8_t)(s[2] - '0'), 8};
    if (s.size() == 3 && s[0] == 'd' && (s[1] == 'b' || s[1] == 'r') && s[2] >= '0' && s[2] <= '7')
        return {RC_DR, (uint8_t)(s[2] - '0'), 8};

    static const char* R64[16] = {"rax","rcx","rdx","rbx","rsp","rbp","rsi","rdi",
                                   "r8","r9","r10","r11","r12","r13","r14","r15"};
    static const char* R32[16] = {"eax","ecx","edx","ebx","esp","ebp","esi","edi",
                                   "r8d","r9d","r10d","r11d","r12d","r13d","r14d","r15d"};
    static const char* R16[16] = {"ax","cx","dx","bx","sp","bp","si","di",
                                   "r8w","r9w","r10w","r11w","r12w","r13w","r14w","r15w"};
    static const char* R8[16]  = {"al","cl","dl","bl","spl","bpl","sil","dil",
                                   "r8b","r9b","r10b","r11b","r12b","r13b","r14b","r15b"};
    for (int i = 0; i < 16; i++) {
        if (s == R64[i]) return {RC_GPR, (uint8_t)i, 8};
        if (s == R32[i]) return {RC_GPR, (uint8_t)i, 4};
        if (s == R16[i]) return {RC_GPR, (uint8_t)i, 2};
        if (s == R8[i])  return {RC_GPR, (uint8_t)i, 1};
    }
    if (s == "ah") return {RC_GPR_HI8, 4, 1};
    if (s == "ch") return {RC_GPR_HI8, 5, 1};
    if (s == "dh") return {RC_GPR_HI8, 6, 1};
    if (s == "bh") return {RC_GPR_HI8, 7, 1};
    return {};
}

bool ExprCtx::lookup_num_label(uint32_t num, bool forward, uint32_t& out_sec, uint32_t& out_off) const {
    if (!nlabels) return false;
    if (!forward) {
        bool found = false;
        for (const auto& l : *nlabels) {
            if (l.num == num && l.stmt_idx <= cur_stmt) {
                out_sec = l.sec_idx;
                out_off = l.offset;
                found = true;
            }
        }
        return found;
    }
    for (const auto& l : *nlabels) {
        if (l.num == num && l.stmt_idx > cur_stmt) {
            out_sec = l.sec_idx;
            out_off = l.offset;
            return true;
        }
    }
    return false;
}

namespace {

struct ExprParser {
    std::string_view s;
    size_t p = 0;
    const ExprCtx& ctx;
    bool ok = true;

    void skip_ws() {
        while (p < s.size() && (s[p] == ' ' || s[p] == '\t')) p++;
    }
    bool match(std::string_view tok) {
        skip_ws();
        if (s.size() - p >= tok.size() && s.substr(p, tok.size()) == tok) {
            p += tok.size();
            return true;
        }
        return false;
    }

    AsmVal parse_expr() { return parse_bitor(); }

    AsmVal parse_bitor() {
        AsmVal a = parse_bitxor();
        while (ok) {
            skip_ws();
            if (p < s.size() && s[p] == '|' && (p + 1 >= s.size() || s[p + 1] != '|')) {
                p++;
                AsmVal b = parse_bitxor();
                if (a.kind != VK_ABS || b.kind != VK_ABS) { ok = false; return {}; }
                a.val |= b.val;
                a.unresolved |= b.unresolved;
            } else break;
        }
        return a;
    }
    AsmVal parse_bitxor() {
        AsmVal a = parse_bitand();
        while (ok) {
            skip_ws();
            if (p < s.size() && s[p] == '^') {
                p++;
                AsmVal b = parse_bitand();
                if (a.kind != VK_ABS || b.kind != VK_ABS) { ok = false; return {}; }
                a.val ^= b.val;
                a.unresolved |= b.unresolved;
            } else break;
        }
        return a;
    }
    AsmVal parse_bitand() {
        AsmVal a = parse_cmp();
        while (ok) {
            skip_ws();
            if (p < s.size() && s[p] == '&' && (p + 1 >= s.size() || s[p + 1] != '&')) {
                p++;
                AsmVal b = parse_cmp();
                if (a.kind != VK_ABS || b.kind != VK_ABS) { ok = false; return {}; }
                a.val &= b.val;
                a.unresolved |= b.unresolved;
            } else break;
        }
        return a;
    }
    AsmVal parse_cmp() {
        AsmVal a = parse_shift();
        while (ok) {
            skip_ws();
            int op = 0;
            if (match("==")) op = 1;
            else if (match("!=")) op = 2;
            else if (match("<=")) op = 3;
            else if (match(">=")) op = 4;
            else if (p < s.size() && s[p] == '<' && (p + 1 >= s.size() || s[p + 1] != '<')) { p++; op = 5; }
            else if (p < s.size() && s[p] == '>' && (p + 1 >= s.size() || s[p + 1] != '>')) { p++; op = 6; }
            else break;
            AsmVal b = parse_shift();
            if (a.kind != VK_ABS || b.kind != VK_ABS) { ok = false; return {}; }
            bool res = false;
            if (op == 1) res = (a.val == b.val);
            else if (op == 2) res = (a.val != b.val);
            else if (op == 3) res = (a.val <= b.val);
            else if (op == 4) res = (a.val >= b.val);
            else if (op == 5) res = (a.val < b.val);
            else if (op == 6) res = (a.val > b.val);
            a.val = res ? -1LL : 0LL;
            a.unresolved |= b.unresolved;
        }
        return a;
    }
    AsmVal parse_shift() {
        AsmVal a = parse_add();
        while (ok) {
            skip_ws();
            if (match("<<")) {
                AsmVal b = parse_add();
                if (a.kind != VK_ABS || b.kind != VK_ABS) { ok = false; return {}; }
                a.val = (int64_t)((uint64_t)a.val << (b.val & 63));
                a.unresolved |= b.unresolved;
            } else if (match(">>")) {
                AsmVal b = parse_add();
                if (a.kind != VK_ABS || b.kind != VK_ABS) { ok = false; return {}; }
                a.val >>= (b.val & 63);
                a.unresolved |= b.unresolved;
            } else break;
        }
        return a;
    }
    AsmVal parse_add() {
        AsmVal a = parse_mul();
        while (ok) {
            skip_ws();
            if (p < s.size() && s[p] == '+') {
                p++;
                AsmVal b = parse_mul();
                bool unres = a.unresolved || b.unresolved;
                if (a.kind == VK_ABS && b.kind == VK_ABS) { a.val += b.val; }
                else if (a.kind != VK_ABS && b.kind == VK_ABS) { a.val += b.val; }
                else if (a.kind == VK_ABS && b.kind != VK_ABS) { b.val += a.val; a = std::move(b); }
                else { ok = false; return {}; }
                a.unresolved = unres;
            } else if (p < s.size() && s[p] == '-') {
                p++;
                AsmVal b = parse_mul();
                bool unres = a.unresolved || b.unresolved;
                if (a.kind == VK_ABS && b.kind == VK_ABS) {
                    a.val -= b.val;
                } else if (a.kind != VK_ABS && b.kind == VK_ABS) {
                    a.val -= b.val;
                } else if (a.kind == VK_SEC_OFF && b.kind == VK_SEC_OFF && a.sec_idx == b.sec_idx) {
                    a.kind = VK_ABS;
                    a.val = a.val - b.val;
                    a.sec_idx = 0;
                } else if (b.kind == VK_SEC_OFF && b.sec_idx == ctx.cur_sec && b.val == (int64_t)ctx.cur_off) {
                    if (a.kind == VK_SEC_OFF)       { a.kind = VK_PCREL_SEC; }
                    else if (a.kind == VK_SYM_OFF)  { a.kind = VK_PCREL_SYM; }
                    else if (a.kind == VK_CLBL_OFF) { a.kind = VK_PCREL_CLBL; }
                    else if (unres) { a = {}; a.kind = VK_ABS; a.val = 0; }
                    else { ok = false; return {}; }
                } else if (unres) {
                    a = {};
                    a.kind = VK_ABS;
                    a.val = 0;
                    a.unresolved = true;
                } else {
                    ok = false; return {};
                }
                a.unresolved = unres;
            } else break;
        }
        return a;
    }
    AsmVal parse_mul() {
        AsmVal a = parse_unary();
        while (ok) {
            skip_ws();
            if (p < s.size() && (s[p] == '*' || s[p] == '/' || s[p] == '%')) {
                char op = s[p++];
                AsmVal b = parse_unary();
                if (a.kind != VK_ABS || b.kind != VK_ABS) { ok = false; return {}; }
                if (op == '*') a.val *= b.val;
                else if (op == '/') { if (b.val == 0) { ok = false; return {}; } a.val /= b.val; }
                else { if (b.val == 0) { ok = false; return {}; } a.val %= b.val; }
                a.unresolved |= b.unresolved;
            } else break;
        }
        return a;
    }
    AsmVal parse_unary() {
        skip_ws();
        if (p < s.size() && s[p] == '+') { p++; return parse_unary(); }
        if (p < s.size() && s[p] == '-') {
            p++;
            AsmVal v = parse_unary();
            if (v.kind != VK_ABS) { ok = false; return {}; }
            v.val = -v.val;
            return v;
        }
        if (p < s.size() && s[p] == '~') {
            p++;
            AsmVal v = parse_unary();
            if (v.kind != VK_ABS) { ok = false; return {}; }
            v.val = ~v.val;
            return v;
        }
        if (p < s.size() && s[p] == '!') {
            p++;
            AsmVal v = parse_unary();
            if (v.kind != VK_ABS) { ok = false; return {}; }
            v.val = !v.val;
            return v;
        }
        return parse_primary();
    }
    AsmVal parse_primary() {
        skip_ws();
        if (p >= s.size()) { ok = false; return {}; }
        if (s[p] == '(') {
            p++;
            AsmVal v = parse_expr();
            skip_ws();
            if (p >= s.size() || s[p] != ')') { ok = false; return {}; }
            p++;
            return v;
        }
        if (s[p] == '.' && (p + 1 >= s.size() || !is_ident_char(s[p + 1]))) {
            p++;
            AsmVal v;
            v.kind = VK_SEC_OFF;
            v.sec_idx = ctx.cur_sec;
            v.val = (int64_t)ctx.cur_off;
            return v;
        }
        if (s[p] >= '0' && s[p] <= '9') {
            size_t st = p;
            if (s[p] == '0' && p + 1 < s.size() && (s[p + 1] == 'x' || s[p + 1] == 'X')) {
                p += 2;
                uint64_t acc = 0;
                while (p < s.size()) {
                    char c = s[p];
                    if (c >= '0' && c <= '9') acc = (acc << 4) | (uint64_t)(c - '0');
                    else if (c >= 'a' && c <= 'f') acc = (acc << 4) | (uint64_t)(c - 'a' + 10);
                    else if (c >= 'A' && c <= 'F') acc = (acc << 4) | (uint64_t)(c - 'A' + 10);
                    else break;
                    p++;
                }
                AsmVal v; v.val = (int64_t)acc; return v;
            }
            uint64_t dec = 0;
            while (p < s.size() && s[p] >= '0' && s[p] <= '9') {
                dec = dec * 10ULL + (uint64_t)(s[p] - '0');
                p++;
            }
            if (p < s.size() && (s[p] == 'b' || s[p] == 'f') && (p + 1 >= s.size() || !is_ident_char(s[p + 1]))) {
                bool fwd = (s[p] == 'f');
                uint32_t lnum = (uint32_t)dec;
                p++;
                uint32_t lsec = 0, loff = 0;
                if (ctx.lookup_num_label(lnum, fwd, lsec, loff)) {
                    AsmVal v;
                    v.kind = VK_SEC_OFF;
                    v.sec_idx = lsec;
                    v.val = (int64_t)loff;
                    return v;
                }
                if (!ctx.has_labels && fwd) {
                    AsmVal v;
                    v.kind = VK_ABS;
                    v.val = 0;
                    v.unresolved = true;
                    return v;
                }
                ok = false;
                return {};
            }
            if (s[st] == '0' && p > st + 1) {
                uint64_t oct = 0;
                for (size_t k = st; k < p; k++) oct = (oct << 3) | (uint64_t)(s[k] - '0');
                dec = oct;
            }
            AsmVal v; v.val = (int64_t)dec; return v;
        }
        if (is_ident_start(s[p])) {
            size_t st = p;
            while (p < s.size() && is_ident_char(s[p])) p++;
            std::string_view nm = s.substr(st, p - st);
            AsmVal v;
            v.kind = (nm.rfind(".Lclbl_", 0) == 0) ? VK_CLBL_OFF : VK_SYM_OFF;
            v.sym = nm;
            return v;
        }
        ok = false;
        return {};
    }
};

} // namespace

bool eval_expr(std::string_view s, const ExprCtx& ctx, AsmVal& out) {
    ExprParser ep{s, 0, ctx, true};
    out = ep.parse_expr();
    ep.skip_ws();
    return ep.ok && ep.p == s.size();
}

} // namespace host_mini_asm::detail
