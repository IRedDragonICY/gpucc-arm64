#include "linker/kernel/lds_parser.hpp"
#include <cctype>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <sstream>

namespace gpucc::klink {

// ============================================================
// Wildcard Glob Matcher (*, ?, [...])
// ============================================================
bool match_wildcard(const char* pat, const char* str) {
    const char* star_p = nullptr;
    const char* star_s = nullptr;
    while (*str) {
        if (*pat == '*') {
            star_p = ++pat;
            star_s = str;
        } else if (*pat == '?') {
            ++pat;
            ++str;
        } else if (*pat == '[') {
            const char* p = pat + 1;
            bool neg = false;
            if (*p == '^' || *p == '!') { neg = true; ++p; }
            bool matched = false;
            unsigned char c = (unsigned char)*str;
            while (*p && *p != ']') {
                if (p[1] == '-' && p[2] && p[2] != ']') {
                    if (c >= (unsigned char)p[0] && c <= (unsigned char)p[2]) matched = true;
                    p += 3;
                } else {
                    if (c == (unsigned char)*p) matched = true;
                    ++p;
                }
            }
            if (*p == ']' && (matched != neg)) {
                pat = p + 1;
                ++str;
            } else if (star_p) {
                pat = star_p;
                str = ++star_s;
            } else {
                return false;
            }
        } else if (*pat == *str) {
            ++pat;
            ++str;
        } else if (star_p) {
            pat = star_p;
            str = ++star_s;
        } else {
            return false;
        }
    }
    while (*pat == '*') ++pat;
    return *pat == '\0';
}

// ============================================================
// Lexer
// ============================================================
namespace {

enum class TokKind : uint8_t {
    Eof,
    Ident,      // identifiers, section names, patterns (in wildcard mode)
    Number,
    String,
    LParen, RParen,
    LBrace, RBrace,
    Semi, Comma, Colon, Question,
    Assign, AddEq, SubEq, MulEq, DivEq, AndEq, OrEq,
    Plus, Minus, Star, Slash, Percent,
    Tilde, Bang,
    Amp, Pipe, Caret,
    AmpAmp, PipePipe,
    EqEq, BangEq, Lt, Le, Gt, Ge,
    Shl, Shr,
};

struct Token {
    TokKind kind = TokKind::Eof;
    std::string text;
    uint64_t num = 0;
    size_t pos = 0;
    int line = 1;
};

static bool is_ident_start(char c) {
    return std::isalpha((unsigned char)c) || c == '_' || c == '.' || c == '$';
}

static bool is_ident_cont(char c) {
    return std::isalnum((unsigned char)c) || c == '_' || c == '.' || c == '$';
}

class Lexer {
public:
    explicit Lexer(const std::string& src) : src_(src) {}

    void skip_ws() {
        while (pos_ < src_.size()) {
            char c = src_[pos_];
            if (c == '\n') { ++line_; ++pos_; continue; }
            if (c == ' ' || c == '\t' || c == '\r' || c == '\f' || c == '\v') { ++pos_; continue; }
            if (c == '/' && pos_ + 1 < src_.size() && src_[pos_ + 1] == '*') {
                pos_ += 2;
                while (pos_ + 1 < src_.size() && !(src_[pos_] == '*' && src_[pos_ + 1] == '/')) {
                    if (src_[pos_] == '\n') ++line_;
                    ++pos_;
                }
                if (pos_ + 1 < src_.size()) pos_ += 2;
                continue;
            }
            if (c == '#' || (c == '/' && pos_ + 1 < src_.size() && src_[pos_ + 1] == '/')) {
                while (pos_ < src_.size() && src_[pos_] != '\n') ++pos_;
                continue;
            }
            break;
        }
    }

    size_t save_pos() const { return pos_; }
    int save_line() const { return line_; }
    void restore(size_t p, int l) { pos_ = p; line_ = l; }

    // Read a single raw pattern token inside *( ... ) where wildcards (*, ?, +, -, /, ., etc.) are part of the name
    std::string next_pattern_word() {
        skip_ws();
        if (pos_ >= src_.size()) return "";
        char c = src_[pos_];
        if (c == ')' || c == '(' || c == '{' || c == '}' || c == ';') return "";
        if (c == '"') {
            ++pos_;
            std::string s;
            while (pos_ < src_.size() && src_[pos_] != '"') {
                if (src_[pos_] == '\\' && pos_ + 1 < src_.size()) { ++pos_; }
                s.push_back(src_[pos_++]);
            }
            if (pos_ < src_.size()) ++pos_;
            return s;
        }
        size_t start = pos_;
        while (pos_ < src_.size()) {
            char ch = src_[pos_];
            if (std::isspace((unsigned char)ch) || ch == ')' || ch == '(' || ch == '{' || ch == '}' || ch == ';' || ch == ',')
                break;
            ++pos_;
        }
        return src_.substr(start, pos_ - start);
    }

    Token next() {
        skip_ws();
        Token t;
        t.pos = pos_;
        t.line = line_;
        if (pos_ >= src_.size()) {
            t.kind = TokKind::Eof;
            return t;
        }
        char c = src_[pos_];

        // Special token: /DISCARD/
        if (c == '/' && src_.compare(pos_, 9, "/DISCARD/") == 0) {
            t.kind = TokKind::Ident;
            t.text = "/DISCARD/";
            pos_ += 9;
            return t;
        }

        // String literal
        if (c == '"') {
            ++pos_;
            t.kind = TokKind::String;
            while (pos_ < src_.size() && src_[pos_] != '"') {
                if (src_[pos_] == '\\' && pos_ + 1 < src_.size()) {
                    ++pos_;
                    char esc = src_[pos_++];
                    if (esc == 'n') t.text.push_back('\n');
                    else if (esc == 't') t.text.push_back('\t');
                    else t.text.push_back(esc);
                } else {
                    if (src_[pos_] == '\n') ++line_;
                    t.text.push_back(src_[pos_++]);
                }
            }
            if (pos_ < src_.size()) ++pos_;
            return t;
        }

        // Number
        if (std::isdigit((unsigned char)c)) {
            size_t start = pos_;
            uint64_t val = 0;
            if (c == '0' && pos_ + 1 < src_.size() && (src_[pos_ + 1] == 'x' || src_[pos_ + 1] == 'X')) {
                pos_ += 2;
                while (pos_ < src_.size() && std::isxdigit((unsigned char)src_[pos_])) {
                    char h = src_[pos_++];
                    val = (val << 4) + (h >= '0' && h <= '9' ? h - '0' : (std::tolower((unsigned char)h) - 'a' + 10));
                }
            } else {
                while (pos_ < src_.size() && std::isdigit((unsigned char)src_[pos_])) {
                    val = val * 10 + (src_[pos_++] - '0');
                }
                if (pos_ < src_.size() && (src_[pos_] == 'k' || src_[pos_] == 'K')) { val <<= 10; ++pos_; }
                else if (pos_ < src_.size() && (src_[pos_] == 'm' || src_[pos_] == 'M')) { val <<= 20; ++pos_; }
            }
            // Skip optional U/L suffixes if any
            while (pos_ < src_.size() && (src_[pos_] == 'u' || src_[pos_] == 'U' || src_[pos_] == 'l' || src_[pos_] == 'L'))
                ++pos_;
            t.kind = TokKind::Number;
            t.num = val;
            t.text = src_.substr(start, pos_ - start);
            return t;
        }

        // Identifier / section name
        if (is_ident_start(c)) {
            size_t start = pos_;
            ++pos_;
            while (pos_ < src_.size() && is_ident_cont(src_[pos_])) ++pos_;
            t.kind = TokKind::Ident;
            t.text = src_.substr(start, pos_ - start);
            return t;
        }

        // Multi-char operators
        char n = (pos_ + 1 < src_.size()) ? src_[pos_ + 1] : '\0';
        auto two = [&](TokKind k, const char* s) {
            t.kind = k; t.text = s; pos_ += 2; return t;
        };
        if (c == '+' && n == '=') return two(TokKind::AddEq, "+=");
        if (c == '-' && n == '=') return two(TokKind::SubEq, "-=");
        if (c == '*' && n == '=') return two(TokKind::MulEq, "*=");
        if (c == '/' && n == '=') return two(TokKind::DivEq, "/=");
        if (c == '&' && n == '=') return two(TokKind::AndEq, "&=");
        if (c == '|' && n == '=') return two(TokKind::OrEq, "|=");
        if (c == '=' && n == '=') return two(TokKind::EqEq, "==");
        if (c == '!' && n == '=') return two(TokKind::BangEq, "!=");
        if (c == '<' && n == '=') return two(TokKind::Le, "<=");
        if (c == '>' && n == '=') return two(TokKind::Ge, ">=");
        if (c == '<' && n == '<') return two(TokKind::Shl, "<<");
        if (c == '>' && n == '>') return two(TokKind::Shr, ">>");
        if (c == '&' && n == '&') return two(TokKind::AmpAmp, "&&");
        if (c == '|' && n == '|') return two(TokKind::PipePipe, "||");

        ++pos_;
        t.text = std::string(1, c);
        switch (c) {
            case '(': t.kind = TokKind::LParen; break;
            case ')': t.kind = TokKind::RParen; break;
            case '{': t.kind = TokKind::LBrace; break;
            case '}': t.kind = TokKind::RBrace; break;
            case ';': t.kind = TokKind::Semi; break;
            case ',': t.kind = TokKind::Comma; break;
            case ':': t.kind = TokKind::Colon; break;
            case '?': t.kind = TokKind::Question; break;
            case '=': t.kind = TokKind::Assign; break;
            case '+': t.kind = TokKind::Plus; break;
            case '-': t.kind = TokKind::Minus; break;
            case '*': t.kind = TokKind::Star; break;
            case '/': t.kind = TokKind::Slash; break;
            case '%': t.kind = TokKind::Percent; break;
            case '~': t.kind = TokKind::Tilde; break;
            case '!': t.kind = TokKind::Bang; break;
            case '&': t.kind = TokKind::Amp; break;
            case '|': t.kind = TokKind::Pipe; break;
            case '^': t.kind = TokKind::Caret; break;
            case '<': t.kind = TokKind::Lt; break;
            case '>': t.kind = TokKind::Gt; break;
            default:  t.kind = TokKind::Eof; break;
        }
        return t;
    }

    Token peek() {
        size_t p = pos_; int l = line_;
        Token t = next();
        pos_ = p; line_ = l;
        return t;
    }

    Token peek2() {
        size_t p = pos_; int l = line_;
        (void)next();
        Token t2 = next();
        pos_ = p; line_ = l;
        return t2;
    }

    const std::string& src() const { return src_; }

private:
    const std::string& src_;
    size_t pos_ = 0;
    int line_ = 1;
};

// ============================================================
// Recursive-Descent Parser
// ============================================================
class Parser {
public:
    explicit Parser(const std::string& text) : lex_(text) {}

    bool parse(LdsScript& out, std::string& err) {
        err_.clear();
        bool seen_sections = false;
        while (true) {
            Token t = lex_.peek();
            if (t.kind == TokKind::Eof) break;
            if (t.kind == TokKind::Semi) { lex_.next(); continue; }

            if (t.kind == TokKind::Ident) {
                if (t.text == "OUTPUT_FORMAT") {
                    lex_.next();
                    expect(TokKind::LParen);
                    Token fmt = lex_.next();
                    out.output_format = fmt.text;
                    // Handle optional 3-arg OUTPUT_FORMAT(def, big, little)
                    while (lex_.peek().kind == TokKind::Comma) {
                        lex_.next();
                        lex_.next();
                    }
                    expect(TokKind::RParen);
                    continue;
                }
                if (t.text == "OUTPUT_ARCH") {
                    lex_.next();
                    expect(TokKind::LParen);
                    // Read everything inside (...) up to ')'
                    std::string arch;
                    int depth = 1;
                    while (depth > 0 && lex_.peek().kind != TokKind::Eof) {
                        Token tk = lex_.next();
                        if (tk.kind == TokKind::LParen) ++depth;
                        else if (tk.kind == TokKind::RParen) { if (--depth == 0) break; }
                        arch += tk.text;
                    }
                    out.output_arch = arch;
                    continue;
                }
                if (t.text == "ENTRY") {
                    lex_.next();
                    expect(TokKind::LParen);
                    out.entry_sym = lex_.next().text;
                    expect(TokKind::RParen);
                    continue;
                }
                if (t.text == "PHDRS") {
                    if (!parse_phdrs(out)) return fail(err);
                    continue;
                }
                if (t.text == "SECTIONS") {
                    seen_sections = true;
                    if (!parse_sections(out)) return fail(err);
                    continue;
                }
                if (t.text == "ASSERT") {
                    auto e = parse_assert();
                    if (!e) return fail(err);
                    if (lex_.peek().kind == TokKind::Semi) lex_.next();
                    out.post_asserts.push_back(std::move(e));
                    continue;
                }
                if (t.text == "PROVIDE" || t.text == "PROVIDE_HIDDEN") {
                    LdsAssign a;
                    if (!parse_provide(a)) return fail(err);
                    if (seen_sections) out.post_assigns.push_back(std::move(a));
                    else out.pre_assigns.push_back(std::move(a));
                    continue;
                }
                // Top-level symbol assignment (e.g. jiffies = jiffies_64; or . = ASSERT(...);)
                LdsAssign a;
                if (!parse_assign(a)) return fail(err);
                if (a.name == "." && a.expr && a.expr->op == ExprOp::CallAssert) {
                    out.post_asserts.push_back(std::move(a.expr));
                } else {
                    if (seen_sections) out.post_assigns.push_back(std::move(a));
                    else out.pre_assigns.push_back(std::move(a));
                }
                continue;
            }

            set_err("Unexpected token '" + t.text + "' at line " + std::to_string(t.line));
            return fail(err);
        }
        return err_.empty();
    }

private:
    Lexer lex_;
    std::string err_;

    void set_err(const std::string& m) { if (err_.empty()) err_ = m; }
    bool fail(std::string& out_err) { out_err = err_; return false; }

    bool expect(TokKind k) {
        Token t = lex_.next();
        if (t.kind != k) {
            set_err("Unexpected token '" + t.text + "' at line " + std::to_string(t.line));
            return false;
        }
        return true;
    }

    static uint32_t phdr_type_from_name(const std::string& s) {
        if (s == "PT_NULL") return 0;
        if (s == "PT_LOAD") return 1;
        if (s == "PT_DYNAMIC") return 2;
        if (s == "PT_INTERP") return 3;
        if (s == "PT_NOTE") return 4;
        if (s == "PT_SHLIB") return 5;
        if (s == "PT_PHDR") return 6;
        if (s == "PT_TLS") return 7;
        if (s == "PT_GNU_STACK") return 0x6474e551u;
        return 1;
    }

    bool parse_phdrs(LdsScript& out) {
        lex_.next(); // PHDRS
        if (!expect(TokKind::LBrace)) return false;
        while (lex_.peek().kind != TokKind::RBrace && lex_.peek().kind != TokKind::Eof) {
            if (lex_.peek().kind == TokKind::Semi) { lex_.next(); continue; }
            LdsPhdr p;
            p.name = lex_.next().text;
            Token tt = lex_.next();
            if (tt.kind == TokKind::Number) p.type = (uint32_t)tt.num;
            else p.type = phdr_type_from_name(tt.text);
            while (lex_.peek().kind != TokKind::Semi && lex_.peek().kind != TokKind::RBrace && lex_.peek().kind != TokKind::Eof) {
                Token kw = lex_.next();
                if (kw.text == "FILEHDR") p.filehdr = true;
                else if (kw.text == "PHDRS") p.phdrs = true;
                else if (kw.text == "FLAGS") {
                    if (!expect(TokKind::LParen)) return false;
                    auto e = parse_expr();
                    if (!e) return false;
                    if (!expect(TokKind::RParen)) return false;
                    LdsEvalEnv dummy;
                    p.has_flags = true;
                    p.flags = (uint32_t)eval_lds_expr(e.get(), dummy).val;
                } else if (kw.text == "AT") {
                    if (!expect(TokKind::LParen)) return false;
                    (void)parse_expr();
                    if (!expect(TokKind::RParen)) return false;
                }
            }
            if (lex_.peek().kind == TokKind::Semi) lex_.next();
            out.phdrs.push_back(std::move(p));
        }
        return expect(TokKind::RBrace);
    }

    bool parse_sections(LdsScript& out) {
        lex_.next(); // SECTIONS
        if (!expect(TokKind::LBrace)) return false;
        while (lex_.peek().kind != TokKind::RBrace && lex_.peek().kind != TokKind::Eof) {
            if (lex_.peek().kind == TokKind::Semi) { lex_.next(); continue; }
            Token t1 = lex_.peek();
            if (t1.kind == TokKind::Ident && t1.text == "ASSERT") {
                LdsSecStmt st;
                st.kind = SecStmtKind::Assert;
                st.assert_expr = parse_assert();
                if (!st.assert_expr) return false;
                if (lex_.peek().kind == TokKind::Semi) lex_.next();
                out.sec_stmts.push_back(std::move(st));
                continue;
            }
            if (t1.kind == TokKind::Ident && (t1.text == "PROVIDE" || t1.text == "PROVIDE_HIDDEN")) {
                LdsSecStmt st;
                st.kind = SecStmtKind::Assign;
                if (!parse_provide(st.assign)) return false;
                out.sec_stmts.push_back(std::move(st));
                continue;
            }
            Token t2 = lex_.peek2();
            bool is_assign = (t2.kind == TokKind::Assign || t2.kind == TokKind::AddEq || t2.kind == TokKind::SubEq);
            if (is_assign) {
                LdsSecStmt st;
                st.kind = SecStmtKind::Assign;
                if (!parse_assign(st.assign)) return false;
                out.sec_stmts.push_back(std::move(st));
                continue;
            }
            // Otherwise it is an output section definition!
            LdsSecStmt st;
            st.kind = SecStmtKind::OutSec;
            if (!parse_out_sec(st.out_sec)) return false;
            out.sec_stmts.push_back(std::move(st));
        }
        return expect(TokKind::RBrace);
    }

    bool parse_provide(LdsAssign& a) {
        Token kw = lex_.next();
        a.kind = (kw.text == "PROVIDE_HIDDEN") ? AssignKind::ProvideHidden : AssignKind::Provide;
        if (!expect(TokKind::LParen)) return false;
        a.name = lex_.next().text;
        if (!expect(TokKind::Assign)) return false;
        a.expr = parse_expr();
        if (!a.expr) return false;
        if (!expect(TokKind::RParen)) return false;
        if (lex_.peek().kind == TokKind::Semi) lex_.next();
        return true;
    }

    bool parse_assign(LdsAssign& a) {
        a.name = lex_.next().text;
        Token op = lex_.next();
        if (op.kind == TokKind::Assign) a.kind = AssignKind::Normal;
        else if (op.kind == TokKind::AddEq) a.kind = AssignKind::AddEq;
        else if (op.kind == TokKind::SubEq) a.kind = AssignKind::SubEq;
        else {
            set_err("Expected assignment operator after '" + a.name + "' at line " + std::to_string(op.line));
            return false;
        }
        a.expr = parse_expr();
        if (!a.expr) return false;
        if (lex_.peek().kind == TokKind::Semi) lex_.next();
        return true;
    }

    std::unique_ptr<LdsExpr> parse_assert() {
        lex_.next(); // ASSERT
        if (!expect(TokKind::LParen)) return nullptr;
        auto cond = parse_expr();
        if (!cond) return nullptr;
        if (!expect(TokKind::Comma)) return nullptr;
        Token msg = lex_.next();
        if (!expect(TokKind::RParen)) return nullptr;
        auto e = std::make_unique<LdsExpr>();
        e->op = ExprOp::CallAssert;
        e->a = std::move(cond);
        e->str = msg.text;
        return e;
    }

    bool parse_out_sec(LdsOutSec& s) {
        Token name_tok = lex_.next();
        s.name = name_tok.text;
        if (s.name == "/DISCARD/") s.is_discard = true;

        // Optional VMA expression and/or (INFO)/(NOLOAD) before ':'
        if (lex_.peek().kind != TokKind::Colon) {
            if (lex_.peek().kind == TokKind::LParen) {
                Token t2 = lex_.peek2();
                if (t2.kind == TokKind::Ident &&
                    (t2.text == "INFO" || t2.text == "NOLOAD" || t2.text == "DSECT" || t2.text == "COPY" || t2.text == "OVERLAY")) {
                    lex_.next(); // '('
                    Token tp = lex_.next();
                    if (tp.text == "NOLOAD") s.is_noload = true;
                    else s.is_info = true;
                    if (!expect(TokKind::RParen)) return false;
                } else {
                    s.vma_expr = parse_expr();
                    if (!s.vma_expr) return false;
                }
            } else {
                s.vma_expr = parse_expr();
                if (!s.vma_expr) return false;
            }
            // Also check for (INFO)/(NOLOAD) after VMA expression
            if (lex_.peek().kind == TokKind::LParen) {
                lex_.next();
                Token tp = lex_.next();
                if (tp.text == "NOLOAD") s.is_noload = true;
                else s.is_info = true;
                if (!expect(TokKind::RParen)) return false;
            }
        }

        if (!expect(TokKind::Colon)) return false;

        // Optional AT(...), ALIGN(...), SUBALIGN(...) before '{'
        while (lex_.peek().kind != TokKind::LBrace && lex_.peek().kind != TokKind::Eof) {
            Token kw = lex_.next();
            if (kw.text == "AT") {
                if (!expect(TokKind::LParen)) return false;
                s.lma_expr = parse_expr();
                if (!s.lma_expr) return false;
                if (!expect(TokKind::RParen)) return false;
            } else if (kw.text == "ALIGN") {
                if (!expect(TokKind::LParen)) return false;
                s.align_expr = parse_expr();
                if (!s.align_expr) return false;
                if (!expect(TokKind::RParen)) return false;
            } else if (kw.text == "SUBALIGN") {
                if (!expect(TokKind::LParen)) return false;
                s.subalign_expr = parse_expr();
                if (!s.subalign_expr) return false;
                if (!expect(TokKind::RParen)) return false;
            } else {
                set_err("Unexpected token '" + kw.text + "' in output section header '" + s.name + "' at line " + std::to_string(kw.line));
                return false;
            }
        }

        if (!expect(TokKind::LBrace)) return false;

        // Parse output section body commands
        while (lex_.peek().kind != TokKind::RBrace && lex_.peek().kind != TokKind::Eof) {
            if (lex_.peek().kind == TokKind::Semi) { lex_.next(); continue; }
            Token t1 = lex_.peek();
            if (t1.kind == TokKind::Ident && t1.text == "CONSTRUCTORS") {
                lex_.next();
                LdsOutSecCmd c;
                c.kind = OutSecCmdKind::Constructors;
                s.cmds.push_back(std::move(c));
                continue;
            }
            if (t1.kind == TokKind::Ident && t1.text == "ASSERT") {
                LdsOutSecCmd c;
                c.kind = OutSecCmdKind::Assert;
                c.assert_expr = parse_assert();
                if (!c.assert_expr) return false;
                if (lex_.peek().kind == TokKind::Semi) lex_.next();
                s.cmds.push_back(std::move(c));
                continue;
            }
            if (t1.kind == TokKind::Ident && (t1.text == "PROVIDE" || t1.text == "PROVIDE_HIDDEN")) {
                LdsOutSecCmd c;
                c.kind = OutSecCmdKind::Assign;
                if (!parse_provide(c.assign)) return false;
                s.cmds.push_back(std::move(c));
                continue;
            }
            if (t1.kind == TokKind::Ident && t1.text == "KEEP") {
                lex_.next();
                if (!expect(TokKind::LParen)) return false;
                LdsOutSecCmd c;
                c.kind = OutSecCmdKind::InputSpec;
                c.input.keep = true;
                if (!parse_input_spec(c.input)) return false;
                if (!expect(TokKind::RParen)) return false;
                if (lex_.peek().kind == TokKind::Semi) lex_.next();
                s.cmds.push_back(std::move(c));
                continue;
            }
            Token t2 = lex_.peek2();
            if (t2.kind == TokKind::Assign || t2.kind == TokKind::AddEq || t2.kind == TokKind::SubEq) {
                LdsOutSecCmd c;
                c.kind = OutSecCmdKind::Assign;
                if (!parse_assign(c.assign)) return false;
                s.cmds.push_back(std::move(c));
                continue;
            }
            // Input section spec: *(...) or filepat(...)
            if (t1.kind == TokKind::Star || t2.kind == TokKind::LParen) {
                LdsOutSecCmd c;
                c.kind = OutSecCmdKind::InputSpec;
                if (!parse_input_spec(c.input)) return false;
                if (lex_.peek().kind == TokKind::Semi) lex_.next();
                s.cmds.push_back(std::move(c));
                continue;
            }
            set_err("Unexpected token '" + t1.text + "' inside section '" + s.name + "' at line " + std::to_string(t1.line));
            return false;
        }

        if (!expect(TokKind::RBrace)) return false;

        // Optional trailing :phdr1 :phdr2 ... and =fill_expr
        while (true) {
            Token t = lex_.peek();
            if (t.kind == TokKind::Colon) {
                lex_.next();
                Token ph = lex_.next();
                s.phdrs.push_back(ph.text);
            } else if (t.kind == TokKind::Assign) {
                lex_.next();
                auto fe = parse_expr();
                if (!fe) return false;
                LdsEvalEnv dummy;
                s.has_fill = true;
                s.fill_val = eval_lds_expr(fe.get(), dummy).val;
            } else {
                break;
            }
        }
        return true;
    }

    bool parse_input_spec(LdsInputSpec& spec) {
        // File pattern (usually '*')
        Token f = lex_.next();
        spec.file_pat = f.text;
        if (!expect(TokKind::LParen)) return false;

        while (true) {
            lex_.skip_ws();
            if (lex_.peek().kind == TokKind::RParen || lex_.peek().kind == TokKind::Eof) break;

            // Check for SORT(...) / SORT_BY_NAME(...) / EXCLUDE_FILE(...)
            size_t sp = lex_.save_pos();
            int sl = lex_.save_line();
            Token maybe = lex_.next();
            if (maybe.kind == TokKind::Ident &&
                (maybe.text == "SORT" || maybe.text == "SORT_BY_NAME" || maybe.text == "SORT_BY_INIT_PRIORITY") &&
                lex_.peek().kind == TokKind::LParen) {
                spec.sort_by_name = true;
                lex_.next(); // '('
                while (true) {
                    std::string w = lex_.next_pattern_word();
                    if (w.empty()) break;
                    spec.sec_pats.push_back(std::move(w));
                }
                if (!expect(TokKind::RParen)) return false;
                continue;
            }
            if (maybe.kind == TokKind::Ident && maybe.text == "EXCLUDE_FILE" && lex_.peek().kind == TokKind::LParen) {
                // Skip EXCLUDE_FILE(...) list
                lex_.next();
                while (lex_.peek().kind != TokKind::RParen && lex_.peek().kind != TokKind::Eof) {
                    if (lex_.next_pattern_word().empty()) break;
                }
                if (!expect(TokKind::RParen)) return false;
                continue;
            }

            // Rewind and read raw wildcard pattern word
            lex_.restore(sp, sl);
            std::string w = lex_.next_pattern_word();
            if (w.empty()) break;
            spec.sec_pats.push_back(std::move(w));
        }

        return expect(TokKind::RParen);
    }

    // ---- Expression Parser (standard C precedence) ----
    std::unique_ptr<LdsExpr> make_bin(ExprOp op, std::unique_ptr<LdsExpr> a, std::unique_ptr<LdsExpr> b) {
        auto e = std::make_unique<LdsExpr>();
        e->op = op; e->a = std::move(a); e->b = std::move(b);
        return e;
    }

    std::unique_ptr<LdsExpr> parse_expr() { return parse_ternary(); }

    std::unique_ptr<LdsExpr> parse_ternary() {
        auto cond = parse_log_or();
        if (!cond) return nullptr;
        if (lex_.peek().kind == TokKind::Question) {
            lex_.next();
            auto tv = parse_expr();
            if (!tv || !expect(TokKind::Colon)) return nullptr;
            auto fv = parse_ternary();
            if (!fv) return nullptr;
            auto e = std::make_unique<LdsExpr>();
            e->op = ExprOp::Ternary;
            e->a = std::move(cond); e->b = std::move(tv); e->c = std::move(fv);
            return e;
        }
        return cond;
    }

    std::unique_ptr<LdsExpr> parse_log_or() {
        auto lhs = parse_log_and();
        while (lhs && lex_.peek().kind == TokKind::PipePipe) {
            lex_.next();
            auto rhs = parse_log_and();
            if (!rhs) return nullptr;
            lhs = make_bin(ExprOp::LogOr, std::move(lhs), std::move(rhs));
        }
        return lhs;
    }

    std::unique_ptr<LdsExpr> parse_log_and() {
        auto lhs = parse_bit_or();
        while (lhs && lex_.peek().kind == TokKind::AmpAmp) {
            lex_.next();
            auto rhs = parse_bit_or();
            if (!rhs) return nullptr;
            lhs = make_bin(ExprOp::LogAnd, std::move(lhs), std::move(rhs));
        }
        return lhs;
    }

    std::unique_ptr<LdsExpr> parse_bit_or() {
        auto lhs = parse_bit_xor();
        while (lhs && lex_.peek().kind == TokKind::Pipe) {
            lex_.next();
            auto rhs = parse_bit_xor();
            if (!rhs) return nullptr;
            lhs = make_bin(ExprOp::BitOr, std::move(lhs), std::move(rhs));
        }
        return lhs;
    }

    std::unique_ptr<LdsExpr> parse_bit_xor() {
        auto lhs = parse_bit_and();
        while (lhs && lex_.peek().kind == TokKind::Caret) {
            lex_.next();
            auto rhs = parse_bit_and();
            if (!rhs) return nullptr;
            lhs = make_bin(ExprOp::BitXor, std::move(lhs), std::move(rhs));
        }
        return lhs;
    }

    std::unique_ptr<LdsExpr> parse_bit_and() {
        auto lhs = parse_equality();
        while (lhs && lex_.peek().kind == TokKind::Amp) {
            lex_.next();
            auto rhs = parse_equality();
            if (!rhs) return nullptr;
            lhs = make_bin(ExprOp::BitAnd, std::move(lhs), std::move(rhs));
        }
        return lhs;
    }

    std::unique_ptr<LdsExpr> parse_equality() {
        auto lhs = parse_relational();
        while (lhs && (lex_.peek().kind == TokKind::EqEq || lex_.peek().kind == TokKind::BangEq)) {
            TokKind k = lex_.next().kind;
            auto rhs = parse_relational();
            if (!rhs) return nullptr;
            lhs = make_bin(k == TokKind::EqEq ? ExprOp::Eq : ExprOp::Ne, std::move(lhs), std::move(rhs));
        }
        return lhs;
    }

    std::unique_ptr<LdsExpr> parse_relational() {
        auto lhs = parse_shift();
        while (lhs) {
            TokKind k = lex_.peek().kind;
            ExprOp op;
            if (k == TokKind::Lt) op = ExprOp::Lt;
            else if (k == TokKind::Le) op = ExprOp::Le;
            else if (k == TokKind::Gt) op = ExprOp::Gt;
            else if (k == TokKind::Ge) op = ExprOp::Ge;
            else break;
            lex_.next();
            auto rhs = parse_shift();
            if (!rhs) return nullptr;
            lhs = make_bin(op, std::move(lhs), std::move(rhs));
        }
        return lhs;
    }

    std::unique_ptr<LdsExpr> parse_shift() {
        auto lhs = parse_add();
        while (lhs && (lex_.peek().kind == TokKind::Shl || lex_.peek().kind == TokKind::Shr)) {
            TokKind k = lex_.next().kind;
            auto rhs = parse_add();
            if (!rhs) return nullptr;
            lhs = make_bin(k == TokKind::Shl ? ExprOp::Shl : ExprOp::Shr, std::move(lhs), std::move(rhs));
        }
        return lhs;
    }

    std::unique_ptr<LdsExpr> parse_add() {
        auto lhs = parse_mul();
        while (lhs && (lex_.peek().kind == TokKind::Plus || lex_.peek().kind == TokKind::Minus)) {
            TokKind k = lex_.next().kind;
            auto rhs = parse_mul();
            if (!rhs) return nullptr;
            lhs = make_bin(k == TokKind::Plus ? ExprOp::Add : ExprOp::Sub, std::move(lhs), std::move(rhs));
        }
        return lhs;
    }

    std::unique_ptr<LdsExpr> parse_mul() {
        auto lhs = parse_unary();
        while (lhs) {
            TokKind k = lex_.peek().kind;
            ExprOp op;
            if (k == TokKind::Star) op = ExprOp::Mul;
            else if (k == TokKind::Slash) op = ExprOp::Div;
            else if (k == TokKind::Percent) op = ExprOp::Mod;
            else break;
            lex_.next();
            auto rhs = parse_unary();
            if (!rhs) return nullptr;
            lhs = make_bin(op, std::move(lhs), std::move(rhs));
        }
        return lhs;
    }

    std::unique_ptr<LdsExpr> parse_unary() {
        Token t = lex_.peek();
        if (t.kind == TokKind::Plus) { lex_.next(); return parse_unary(); }
        if (t.kind == TokKind::Minus) {
            lex_.next();
            auto e = std::make_unique<LdsExpr>();
            e->op = ExprOp::UnaryNeg; e->a = parse_unary();
            return e->a ? std::move(e) : nullptr;
        }
        if (t.kind == TokKind::Tilde) {
            lex_.next();
            auto e = std::make_unique<LdsExpr>();
            e->op = ExprOp::UnaryBitNot; e->a = parse_unary();
            return e->a ? std::move(e) : nullptr;
        }
        if (t.kind == TokKind::Bang) {
            lex_.next();
            auto e = std::make_unique<LdsExpr>();
            e->op = ExprOp::UnaryLogNot; e->a = parse_unary();
            return e->a ? std::move(e) : nullptr;
        }
        return parse_primary();
    }

    std::unique_ptr<LdsExpr> parse_primary() {
        Token t = lex_.peek();
        if (t.kind == TokKind::Number) {
            lex_.next();
            auto e = std::make_unique<LdsExpr>();
            e->op = ExprOp::Const; e->imm = t.num;
            return e;
        }
        if (t.kind == TokKind::LParen) {
            lex_.next();
            auto e = parse_expr();
            if (!e || !expect(TokKind::RParen)) return nullptr;
            return e;
        }
        if (t.kind == TokKind::Ident) {
            if (t.text == ".") {
                lex_.next();
                auto e = std::make_unique<LdsExpr>();
                e->op = ExprOp::Dot;
                return e;
            }
            if (t.text == "ASSERT") return parse_assert();
            if (lex_.peek2().kind == TokKind::LParen) {
                lex_.next(); // fn name
                lex_.next(); // '('
                auto e = std::make_unique<LdsExpr>();
                if (t.text == "ALIGN") {
                    auto a1 = parse_expr();
                    if (!a1) return nullptr;
                    if (lex_.peek().kind == TokKind::Comma) {
                        lex_.next();
                        auto a2 = parse_expr();
                        if (!a2) return nullptr;
                        e->op = ExprOp::CallAlign2; e->a = std::move(a1); e->b = std::move(a2);
                    } else {
                        e->op = ExprOp::CallAlign1; e->a = std::move(a1);
                    }
                } else if (t.text == "ABSOLUTE") {
                    e->op = ExprOp::CallAbsolute;
                    e->a = parse_expr();
                    if (!e->a) return nullptr;
                } else if (t.text == "ADDR" || t.text == "LOADADDR" || t.text == "SIZEOF" || t.text == "DEFINED" || t.text == "CONSTANT") {
                    if (t.text == "ADDR") e->op = ExprOp::CallAddr;
                    else if (t.text == "LOADADDR") e->op = ExprOp::CallLoadAddr;
                    else if (t.text == "SIZEOF") e->op = ExprOp::CallSizeof;
                    else if (t.text == "DEFINED") e->op = ExprOp::CallDefined;
                    else e->op = ExprOp::CallConstant;
                    e->str = lex_.next().text;
                } else if (t.text == "MAX" || t.text == "MIN") {
                    e->op = (t.text == "MAX") ? ExprOp::CallMax : ExprOp::CallMin;
                    e->a = parse_expr();
                    if (!e->a || !expect(TokKind::Comma)) return nullptr;
                    e->b = parse_expr();
                    if (!e->b) return nullptr;
                } else if (t.text == "SEGMENT_START") {
                    e->op = ExprOp::CallSegmentStart;
                    e->str = lex_.next().text;
                    if (!expect(TokKind::Comma)) return nullptr;
                    e->a = parse_expr();
                    if (!e->a) return nullptr;
                } else if (t.text == "DATA_SEGMENT_ALIGN") {
                    e->op = ExprOp::CallDataSegAlign;
                    e->a = parse_expr();
                    if (!e->a || !expect(TokKind::Comma)) return nullptr;
                    e->b = parse_expr();
                    if (!e->b) return nullptr;
                } else {
                    set_err("Unknown linker script function '" + t.text + "' at line " + std::to_string(t.line));
                    return nullptr;
                }
                if (!expect(TokKind::RParen)) return nullptr;
                return e;
            }
            lex_.next();
            auto e = std::make_unique<LdsExpr>();
            e->op = ExprOp::Ident; e->str = t.text;
            return e;
        }
        set_err("Expected expression near '" + t.text + "' at line " + std::to_string(t.line));
        return nullptr;
    }
};

} // namespace

bool parse_lds(const std::string& text, LdsScript& out, std::string& err) {
    Parser p(text);
    return p.parse(out, err);
}

bool parse_lds_file(const std::string& path, LdsScript& out, std::string& err) {
    std::ifstream f(path);
    if (!f) {
        err = "Failed to open linker script: " + path;
        return false;
    }
    std::ostringstream ss;
    ss << f.rdbuf();
    return parse_lds(ss.str(), out, err);
}

static uint64_t align_up_u64(uint64_t v, uint64_t a) {
    if (a <= 1) return v;
    return (v + a - 1) & ~(a - 1);
}

EvalVal eval_lds_expr(const LdsExpr* e, LdsEvalEnv& env) {
    EvalVal r;
    if (!e) { r.ok = false; return r; }

    switch (e->op) {
        case ExprOp::Const:
            r.val = e->imm; r.is_abs = true; return r;
        case ExprOp::Dot:
            r.val = env.dot; r.sec_idx = env.current_out_sec; return r;
        case ExprOp::Ident: {
            if (e->str == "SIZEOF_HEADERS" || e->str == "sizeof_headers") {
                r.val = env.sizeof_headers;
                r.is_abs = true;
                return r;
            }
            if (!env.lookup_sym || !env.lookup_sym(e->str, r.val, r.is_abs, r.sec_idx)) {
                r.ok = false;
            }
            return r;
        }
        case ExprOp::UnaryNeg: {
            auto a = eval_lds_expr(e->a.get(), env);
            r.ok = a.ok; r.val = (uint64_t)(-(int64_t)a.val); r.is_abs = true;
            return r;
        }
        case ExprOp::UnaryBitNot: {
            auto a = eval_lds_expr(e->a.get(), env);
            r.ok = a.ok; r.val = ~a.val; r.is_abs = true;
            return r;
        }
        case ExprOp::UnaryLogNot: {
            auto a = eval_lds_expr(e->a.get(), env);
            r.ok = a.ok; r.val = a.val ? 0 : 1; r.is_abs = true;
            return r;
        }
        case ExprOp::Ternary: {
            auto c = eval_lds_expr(e->a.get(), env);
            if (!c.ok) { r.ok = false; return r; }
            return eval_lds_expr(c.val ? e->b.get() : e->c.get(), env);
        }
        case ExprOp::CallAlign1: {
            auto a = eval_lds_expr(e->a.get(), env);
            r.ok = a.ok; r.val = align_up_u64(env.dot, a.val); r.sec_idx = env.current_out_sec;
            return r;
        }
        case ExprOp::CallAlign2: {
            auto v = eval_lds_expr(e->a.get(), env);
            auto a = eval_lds_expr(e->b.get(), env);
            r.ok = v.ok && a.ok; r.val = align_up_u64(v.val, a.val); r.sec_idx = v.sec_idx;
            return r;
        }
        case ExprOp::CallAbsolute: {
            auto a = eval_lds_expr(e->a.get(), env);
            r.ok = a.ok; r.val = a.val; r.is_abs = true; r.sec_idx = -1;
            return r;
        }
        case ExprOp::CallAddr:
        case ExprOp::CallLoadAddr:
        case ExprOp::CallSizeof: {
            uint64_t vma = 0, lma = 0, sz = 0;
            if (!env.lookup_sec || !env.lookup_sec(e->str, vma, lma, sz)) {
                if (e->op == ExprOp::CallSizeof) {
                    // Missing/empty section has SIZEOF == 0
                    r.val = 0; r.is_abs = true; return r;
                }
                r.ok = false; return r;
            }
            if (e->op == ExprOp::CallAddr) r.val = vma;
            else if (e->op == ExprOp::CallLoadAddr) r.val = lma;
            else r.val = sz;
            r.is_abs = true;
            return r;
        }
        case ExprOp::CallDefined: {
            uint64_t v = 0; bool ab = false; int32_t si = -1;
            bool def = env.is_defined ? env.is_defined(e->str)
                                      : (env.lookup_sym && env.lookup_sym(e->str, v, ab, si));
            r.val = def ? 1 : 0;
            r.is_abs = true;
            return r;
        }
        case ExprOp::CallConstant: {
            if (e->str == "MAXPAGESIZE") r.val = env.max_page_size;
            else if (e->str == "COMMONPAGESIZE") r.val = env.common_page_size;
            else r.val = 0x1000;
            r.is_abs = true;
            return r;
        }
        case ExprOp::CallMax: {
            auto a = eval_lds_expr(e->a.get(), env);
            auto b = eval_lds_expr(e->b.get(), env);
            r.ok = a.ok && b.ok; r.val = a.val > b.val ? a.val : b.val; r.is_abs = true;
            return r;
        }
        case ExprOp::CallMin: {
            auto a = eval_lds_expr(e->a.get(), env);
            auto b = eval_lds_expr(e->b.get(), env);
            r.ok = a.ok && b.ok; r.val = a.val < b.val ? a.val : b.val; r.is_abs = true;
            return r;
        }
        case ExprOp::CallSegmentStart: {
            auto a = eval_lds_expr(e->a.get(), env);
            r.ok = a.ok; r.val = a.val; r.is_abs = true;
            return r;
        }
        case ExprOp::CallDataSegAlign: {
            auto a = eval_lds_expr(e->a.get(), env);
            r.ok = a.ok; r.val = align_up_u64(env.dot, a.val); r.is_abs = true;
            return r;
        }
        case ExprOp::CallAssert: {
            auto c = eval_lds_expr(e->a.get(), env);
            if (!c.ok) { r.ok = false; return r; }
            if (c.val == 0) env.assert_errors.push_back(e->str);
            r.val = env.dot; r.sec_idx = env.current_out_sec;
            return r;
        }
        default: break;
    }

    auto a = eval_lds_expr(e->a.get(), env);
    auto b = eval_lds_expr(e->b.get(), env);
    r.ok = a.ok && b.ok;
    if (!r.ok) return r;
    r.is_abs = a.is_abs && b.is_abs;
    if (!r.is_abs) r.sec_idx = (a.sec_idx >= 0) ? a.sec_idx : b.sec_idx;

    switch (e->op) {
        case ExprOp::Add:    r.val = a.val + b.val; break;
        case ExprOp::Sub:    r.val = a.val - b.val; break;
        case ExprOp::Mul:    r.val = a.val * b.val; break;
        case ExprOp::Div:    r.val = b.val ? (a.val / b.val) : 0; break;
        case ExprOp::Mod:    r.val = b.val ? (a.val % b.val) : 0; break;
        case ExprOp::Shl:    r.val = a.val << (b.val & 63); break;
        case ExprOp::Shr:    r.val = a.val >> (b.val & 63); break;
        case ExprOp::BitAnd: r.val = a.val & b.val; break;
        case ExprOp::BitOr:  r.val = a.val | b.val; break;
        case ExprOp::BitXor: r.val = a.val ^ b.val; break;
        case ExprOp::Eq:     r.val = (a.val == b.val) ? 1 : 0; r.is_abs = true; break;
        case ExprOp::Ne:     r.val = (a.val != b.val) ? 1 : 0; r.is_abs = true; break;
        case ExprOp::Lt:     r.val = (a.val <  b.val) ? 1 : 0; r.is_abs = true; break;
        case ExprOp::Le:     r.val = (a.val <= b.val) ? 1 : 0; r.is_abs = true; break;
        case ExprOp::Gt:     r.val = (a.val >  b.val) ? 1 : 0; r.is_abs = true; break;
        case ExprOp::Ge:     r.val = (a.val >= b.val) ? 1 : 0; r.is_abs = true; break;
        case ExprOp::LogAnd: r.val = (a.val && b.val) ? 1 : 0; r.is_abs = true; break;
        case ExprOp::LogOr:  r.val = (a.val || b.val) ? 1 : 0; r.is_abs = true; break;
        default: r.ok = false; break;
    }
    return r;
}

} // namespace gpucc::klink
