#pragma once
#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

namespace gpucc::klink {

// ============================================================
// GNU Linker Script AST & Evaluator
// Supports Linux vmlinux.lds (SMP + UP) & compressed/vmlinux.lds
// ============================================================

enum class ExprOp : uint8_t {
    Const,
    Dot,
    Ident,
    UnaryNeg,
    UnaryBitNot,
    UnaryLogNot,
    Add,
    Sub,
    Mul,
    Div,
    Mod,
    Shl,
    Shr,
    BitAnd,
    BitOr,
    BitXor,
    Eq,
    Ne,
    Lt,
    Le,
    Gt,
    Ge,
    LogAnd,
    LogOr,
    Ternary,
    CallAlign1,     // ALIGN(a) -> ALIGN(., a)
    CallAlign2,     // ALIGN(v, a)
    CallAbsolute,   // ABSOLUTE(x)
    CallAddr,       // ADDR(sec)
    CallLoadAddr,   // LOADADDR(sec)
    CallSizeof,     // SIZEOF(sec)
    CallDefined,    // DEFINED(sym)
    CallMax,        // MAX(a, b)
    CallMin,        // MIN(a, b)
    CallConstant,   // CONSTANT(MAXPAGESIZE|COMMONPAGESIZE)
    CallAssert,     // ASSERT(cond, "msg")
    CallSegmentStart,
    CallDataSegAlign,
};

struct LdsExpr {
    ExprOp op = ExprOp::Const;
    uint64_t imm = 0;
    std::string str;   // identifier, section name, or assert message
    std::unique_ptr<LdsExpr> a;
    std::unique_ptr<LdsExpr> b;
    std::unique_ptr<LdsExpr> c;
};

struct LdsPhdr {
    std::string name;
    uint32_t type = 1; // PT_LOAD
    bool has_flags = false;
    uint32_t flags = 0;
    bool filehdr = false;
    bool phdrs = false;
};

enum class AssignKind : uint8_t {
    Normal,         // sym = expr
    AddEq,          // sym += expr
    SubEq,          // sym -= expr
    Provide,        // PROVIDE(sym = expr)
    ProvideHidden,  // PROVIDE_HIDDEN(sym = expr)
};

struct LdsAssign {
    std::string name; // "." for location counter
    AssignKind kind = AssignKind::Normal;
    std::unique_ptr<LdsExpr> expr;
};

struct LdsInputSpec {
    std::string file_pat = "*";
    std::vector<std::string> sec_pats;
    bool keep = false;
    bool sort_by_name = false;
};

enum class OutSecCmdKind : uint8_t {
    Assign,
    InputSpec,
    Assert,
    Constructors,
};

struct LdsOutSecCmd {
    OutSecCmdKind kind = OutSecCmdKind::Assign;
    LdsAssign assign;
    LdsInputSpec input;
    std::unique_ptr<LdsExpr> assert_expr;
};

struct LdsOutSec {
    std::string name;
    bool is_discard = false;
    bool is_info = false;   // (INFO) / (DSECT) / (COPY) / (OVERLAY)
    bool is_noload = false; // (NOLOAD)
    std::unique_ptr<LdsExpr> vma_expr;
    std::unique_ptr<LdsExpr> lma_expr;      // AT(...)
    std::unique_ptr<LdsExpr> align_expr;    // ALIGN(...)
    std::unique_ptr<LdsExpr> subalign_expr; // SUBALIGN(...)
    std::vector<LdsOutSecCmd> cmds;
    std::vector<std::string> phdrs;         // :text :note
    bool has_fill = false;
    uint64_t fill_val = 0;
};

enum class SecStmtKind : uint8_t {
    Assign,
    OutSec,
    Assert,
};

struct LdsSecStmt {
    SecStmtKind kind = SecStmtKind::Assign;
    LdsAssign assign;
    LdsOutSec out_sec;
    std::unique_ptr<LdsExpr> assert_expr;
};

struct LdsScript {
    std::string output_format;
    std::string output_arch;
    std::string entry_sym;
    std::vector<LdsPhdr> phdrs;
    std::vector<LdsAssign> pre_assigns;
    std::vector<LdsSecStmt> sec_stmts;
    std::vector<LdsAssign> post_assigns;
    std::vector<std::unique_ptr<LdsExpr>> post_asserts;
};

// Parse GNU linker script text into AST. Returns false and fills err on syntax error.
bool parse_lds(const std::string& text, LdsScript& out, std::string& err);
bool parse_lds_file(const std::string& path, LdsScript& out, std::string& err);

// Standard glob wildcard matching (*, ?, [...])
bool match_wildcard(const char* pat, const char* str);

// Evaluation result with provenance (for ABSOLUTE vs section-relative symbol tracking)
struct EvalVal {
    uint64_t val = 0;
    bool ok = true;
    bool is_abs = false;
    int32_t sec_idx = -1; // output section index if section-relative, -1 if absolute/none
};

struct LdsEvalEnv {
    uint64_t dot = 0;
    uint64_t max_page_size = 0x200000;
    uint64_t common_page_size = 0x1000;
    uint64_t sizeof_headers = 0x120;
    int32_t current_out_sec = -1;
    std::function<bool(const std::string&, uint64_t& val, bool& is_abs, int32_t& sec_idx)> lookup_sym;
    std::function<bool(const std::string&)> is_defined;
    std::function<bool(const std::string&, uint64_t& vma, uint64_t& lma, uint64_t& size)> lookup_sec;
    std::vector<std::string> assert_errors;
};

EvalVal eval_lds_expr(const LdsExpr* e, LdsEvalEnv& env);

} // namespace gpucc::klink
