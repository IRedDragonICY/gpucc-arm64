#pragma once
#include "core/dev_utils.cuh"
#include "backend/shared/type_pool.cuh"
#include "backend/shared/x86_enc_dev.cuh"
#include "backend/decl/decl_types.hpp"

// Deduplicated GNU __attribute__ FNV-1a hashes (shared across attribute parser & warp scanners)
namespace decl_attr_hash {
static constexpr uint64_t H_PACKED   = fnv1a_cstr("packed");
static constexpr uint64_t H_PPACKED  = fnv1a_cstr("__packed__");
static constexpr uint64_t H_USED     = fnv1a_cstr("used");
static constexpr uint64_t H_PUSED    = fnv1a_cstr("__used__");
static constexpr uint64_t H_CTOR     = fnv1a_cstr("constructor");
static constexpr uint64_t H_PCTOR    = fnv1a_cstr("__constructor__");
static constexpr uint64_t H_DTOR     = fnv1a_cstr("destructor");
static constexpr uint64_t H_PDTOR    = fnv1a_cstr("__destructor__");
static constexpr uint64_t H_ALIGNED  = fnv1a_cstr("aligned");
static constexpr uint64_t H_PALIGNED = fnv1a_cstr("__aligned__");
static constexpr uint64_t H_WEAK     = fnv1a_cstr("weak");
static constexpr uint64_t H_PWEAK    = fnv1a_cstr("__weak__");
static constexpr uint64_t H_SECTION  = fnv1a_cstr("section");
static constexpr uint64_t H_PSECTION = fnv1a_cstr("__section__");
static constexpr uint64_t H_ALIAS    = fnv1a_cstr("alias");
static constexpr uint64_t H_PALIAS   = fnv1a_cstr("__alias__");
static constexpr uint64_t H_MODE     = fnv1a_cstr("mode");
static constexpr uint64_t H_PMODE    = fnv1a_cstr("__mode__");
static constexpr uint64_t H_CLEANUP  = fnv1a_cstr("cleanup");
static constexpr uint64_t H_PCLEANUP = fnv1a_cstr("__cleanup__");
static constexpr uint64_t H_SEG_GS   = fnv1a_cstr("__seg_gs");
static constexpr uint64_t H_SEG_FS   = fnv1a_cstr("__seg_fs");
} // namespace decl_attr_hash

struct TokCursor {
    const TokenStreamSoA* ts;
    const uint8_t*  kinds;
    const uint32_t* offs;
    const uint32_t* lens;
    const uint64_t* vals;
    const char*     src;
    uint32_t pos;
    uint32_t end;
    void*    dscr;

    __device__ __forceinline__ TokCursor()
        : ts(nullptr), kinds(nullptr), offs(nullptr), lens(nullptr), vals(nullptr), src(nullptr), pos(0), end(0), dscr(nullptr) {}
    __device__ __forceinline__ TokCursor(const TokenStreamSoA* ts_, uint32_t pos_, uint32_t end_, void* dscr_ = nullptr)
        : ts(ts_), kinds(ts_->d_kind), offs(ts_->d_off), lens(ts_->d_len), vals(ts_->d_val), src(ts_->d_src),
          pos(pos_), end(end_), dscr(dscr_) {}

    __device__ __forceinline__ uint8_t kind(uint32_t off = 0) const {
        uint32_t i = pos + off;
        return (i < end) ? __ldg(kinds + i) : TK_EOF;
    }
    __device__ __forceinline__ uint32_t tok_off(uint32_t off = 0) const {
        uint32_t i = pos + off;
        return (i < end) ? __ldg(offs + i) : 0;
    }
    __device__ __forceinline__ uint32_t tok_len(uint32_t off = 0) const {
        uint32_t i = pos + off;
        return (i < end) ? __ldg(lens + i) : 0;
    }
    __device__ __forceinline__ uint64_t tok_val(uint32_t off = 0) const {
        uint32_t i = pos + off;
        return (i < end) ? __ldg(vals + i) : 0;
    }
    __device__ __forceinline__ uint16_t tok_flags(uint32_t off = 0) const {
        uint32_t i = pos + off;
        return (i < end) ? __ldg(ts->d_flags + i) : 0;
    }
    __device__ __forceinline__ const char* tok_str(uint32_t off = 0) const {
        return src + tok_off(off);
    }
    __device__ __forceinline__ bool match(uint8_t k) {
        if (kind() == k) { pos++; return true; }
        return false;
    }
    __device__ __forceinline__ void skip_balanced(uint8_t open_k, uint8_t close_k) {
        if (kind() != open_k) return;
        if (open_k == TK_LBRACE) {
            uint32_t m = __ldg(ts->d_match + pos);
            if (m != UINT32_MAX && m < end) { pos = m + 1; return; }
        }
        int d = 1;
        pos++;
        while (pos < end && d > 0) {
            uint8_t k = __ldg(kinds + pos);
            pos++;
            if (k == open_k) d++;
            else if (k == close_k) d--;
        }
    }
};

// Parsed storage class & specifiers flags
enum SpecFlags : uint16_t {
    SF_NONE     = 0,
    SF_TYPEDEF  = 1 << 0,
    SF_EXTERN   = 1 << 1,
    SF_STATIC   = 1 << 2,
    SF_INLINE   = 1 << 3,
    SF_REGISTER = 1 << 4,
    SF_PACKED   = 1 << 5,
    SF_USED     = 1 << 6,
    SF_CONST    = 1 << 7,
    SF_WEAK     = 1 << 8,
    SF_VOLATILE = 1 << 9,
    SF_SEG_GS   = 1 << 10,
    SF_SEG_FS   = 1 << 11,
};

struct DeclAttrInfo {
    uint32_t sec_off;
    uint32_t sec_len;
    uint32_t alias_off;
    uint32_t alias_len;
    uint32_t asm_off;
    uint32_t asm_len;
    uint64_t cleanup_hash;
    uint32_t cleanup_off;
    uint32_t cleanup_len;
    uint8_t  mode_bytes; // 0 = none, 1=QI, 2=HI, 4=SI, 8=DI, 16=TI
};

struct ParsedDecl {
    uint32_t type_id;
    uint32_t name_tok;   // UINT32_MAX if abstract / unnamed
    uint32_t asm_off;
    uint32_t asm_len;
    uint16_t align_override;
    uint16_t flags;
};


struct LocalTypedefTable {
    const LocalTypedefEntry* entries;
    uint32_t count;
    const LocalVar* locals = nullptr;
    const int16_t*  local_hash = nullptr;
    const TuEnv*    env = nullptr;

    __device__ inline int32_t find(const char* src, uint64_t h, const char* nm, uint32_t len) const {
        if (!entries) return -1;
        for (int32_t i = (int32_t)count - 1; i >= 0; i--) {
            const char* p = env ? tu_str_ptr(*env, src, entries[i].off) : (src + entries[i].off);
            if (entries[i].hash == h && entries[i].len == len &&
                dev_streq(p, entries[i].len, nm, len)) {
                return (int32_t)entries[i].type_id;
            }
        }
        return -1;
    }

    __device__ inline int32_t find_local_var(const char* src, uint64_t h, const char* nm, uint32_t len) const {
        if (!locals || !local_hash) return -1;
        int32_t i = (int32_t)local_hash[(uint32_t)(h & 255u)];
        while (i >= 0) {
            const LocalVar& lv = locals[i];
            const char* p = env ? tu_str_ptr(*env, src, lv.name_off) : (src + lv.name_off);
            if (lv.name_hash == h && lv.name_len == len &&
                dev_streq(p, lv.name_len, nm, len)) {
                return i;
            }
            i = (int32_t)lv.prev_local;
        }
        return -1;
    }
};

// Forward declarations for mutual recursion (bounded depth)
static __device__ __noinline__ uint32_t parse_type_specifiers(
    TokCursor& cur, TuEnv& env, uint16_t& out_flags, uint16_t& out_align, int depth,
    const LocalTypedefTable* ltabs = nullptr, DeclAttrInfo* attr = nullptr);
static __device__ __noinline__ uint32_t parse_declarator(
    TokCursor& cur, TuEnv& env, uint32_t base_tid, uint32_t& out_name_tok, bool allow_abstract, int depth,
    const LocalTypedefTable* ltabs = nullptr,
    uint16_t* io_flags = nullptr, uint16_t* io_align = nullptr, DeclAttrInfo* io_attr = nullptr);
static __device__ __noinline__ uint32_t parse_type_name(TokCursor& cur, TuEnv& env, int depth,
    const LocalTypedefTable* ltabs = nullptr);
static __device__ __noinline__ int64_t  parse_const_expr(TokCursor& cur, TuEnv& env, int depth);
static __device__ __noinline__ void     ensure_type_complete(TuEnv& env, const TokenStreamSoA* ts, uint32_t tid, void* dscr, int depth = 0);

__device__ __forceinline__ void tu_upsert_cdata_item(
    TuEnv& env, uint32_t sid, uint32_t doff, uint32_t sz, uint32_t al, uint8_t vsec, bool is_new = false)
{
    if (vsec < SEC_FIRST_CUSTOM || !env.cdata_items) return;
    if (!is_new) {
        for (uint32_t ck = 0; ck < env.num_cdata_items; ck++) {
            if (env.cdata_items[ck].sym_id == sid) {
                env.cdata_items[ck] = {sid, doff, sz, al, 0, (uint8_t)(vsec - SEC_FIRST_CUSTOM), {0,0,0}};
                return;
            }
        }
    }
    if (env.num_cdata_items < env.max_cdata_items) {
        env.cdata_items[env.num_cdata_items++] = {sid, doff, sz, al, 0, (uint8_t)(vsec - SEC_FIRST_CUSTOM), {0,0,0}};
    }
}


// Skip GNU __attribute__((...)), __extension__, __asm__(...), _Alignas(...)
__device__ inline void skip_gnu_attrs(
    TokCursor& cur, TuEnv& env, uint16_t& flags, uint16_t& align_ov,
    uint32_t* asm_off = nullptr, uint32_t* asm_len = nullptr, DeclAttrInfo* attr = nullptr)
{
    using namespace decl_attr_hash;

    while (cur.pos < cur.end) {
        uint8_t k = cur.kind();
        if (k == TK_EXTENSION || k == TK_NORETURN || k == TK_THREAD) {
            cur.pos++;
            continue;
        }
        if (k == TK_ATTRIBUTE) {
            cur.pos++;
            if (cur.kind() == TK_LPAREN) {
                uint32_t scan = cur.pos;
                cur.skip_balanced(TK_LPAREN, TK_RPAREN);
                // Hash-filtered scan: 99.9% of attributes reject in 1 register compare (0 d_src loads!)
                for (uint32_t i = scan; i < cur.pos; i++) {
                    if (cur.ts->d_kind[i] == TK_IDENT) {
                        uint64_t h = cur.ts->d_val[i];
                        if (h == H_PACKED || h == H_PPACKED) {
                            flags |= SF_PACKED;
                        } else if (h == H_USED || h == H_PUSED || h == H_CTOR || h == H_PCTOR || h == H_DTOR || h == H_PDTOR) {
                            flags |= SF_USED;
                        } else if (h == H_WEAK || h == H_PWEAK) {
                            flags |= SF_WEAK;
                        } else if ((h == H_SECTION || h == H_PSECTION) && attr &&
                                   i + 2 < cur.pos && cur.ts->d_kind[i+1] == TK_LPAREN && cur.ts->d_kind[i+2] == TK_STR) {
                            if (i + 3 < cur.pos && cur.ts->d_kind[i+3] == TK_STR && env.synth_names) {
                                // Concatenate adjacent string literals: e.g. section("__" "fair" "_sched_class") or ".vvar_" "pvclock_page"!
                                uint32_t j = i + 2, tot = 0;
                                while (j < cur.pos && cur.ts->d_kind[j] == TK_STR) {
                                    uint32_t sl = cur.ts->d_len[j];
                                    if (sl >= 2) tot += sl - 2;
                                    j++;
                                }
                                uint32_t dst_off = tu_alloc_synth(env, tot + 1);
                                if (tot > 0 && dst_off != UINT32_MAX) {
                                    uint32_t wp = dst_off;
                                    for (uint32_t k = i + 2; k < j; k++) {
                                        uint32_t so = cur.ts->d_off[k], sl = cur.ts->d_len[k];
                                        if (sl >= 2) {
                                            for (uint32_t c = 0; c < sl - 2; c++) env.synth_names[wp++] = cur.ts->d_src[so + 1 + c];
                                        }
                                    }
                                    env.synth_names[wp] = '\0';
                                    attr->sec_off = 0x80000000u | dst_off;
                                    attr->sec_len = tot;
                                }
                                i = j - 1;
                            } else {
                                uint32_t so = cur.ts->d_off[i+2], sl = cur.ts->d_len[i+2];
                                if (sl >= 2) { attr->sec_off = so + 1; attr->sec_len = sl - 2; }
                            }
                        } else if ((h == H_ALIAS || h == H_PALIAS) && attr &&
                                   i + 2 < cur.pos && cur.ts->d_kind[i+1] == TK_LPAREN && cur.ts->d_kind[i+2] == TK_STR) {
                            if (i + 3 < cur.pos && cur.ts->d_kind[i+3] == TK_STR && env.synth_names) {
                                uint32_t j = i + 2, tot = 0;
                                while (j < cur.pos && cur.ts->d_kind[j] == TK_STR) {
                                    uint32_t sl = cur.ts->d_len[j];
                                    if (sl >= 2) tot += sl - 2;
                                    j++;
                                }
                                uint32_t dst_off = tu_alloc_synth(env, tot + 1);
                                if (tot > 0 && dst_off != UINT32_MAX) {
                                    uint32_t wp = dst_off;
                                    for (uint32_t k = i + 2; k < j; k++) {
                                        uint32_t so = cur.ts->d_off[k], sl = cur.ts->d_len[k];
                                        if (sl >= 2) {
                                            for (uint32_t c = 0; c < sl - 2; c++) env.synth_names[wp++] = cur.ts->d_src[so + 1 + c];
                                        }
                                    }
                                    env.synth_names[wp] = '\0';
                                    attr->alias_off = 0x80000000u | dst_off;
                                    attr->alias_len = tot;
                                }
                                i = j - 1;
                            } else {
                                uint32_t so = cur.ts->d_off[i+2], sl = cur.ts->d_len[i+2];
                                if (sl >= 2) { attr->alias_off = so + 1; attr->alias_len = sl - 2; }
                            }
                        } else if ((h == H_CLEANUP || h == H_PCLEANUP) && attr &&
                                   i + 2 < cur.pos && cur.ts->d_kind[i+1] == TK_LPAREN && cur.ts->d_kind[i+2] == TK_IDENT) {
                            attr->cleanup_hash = cur.ts->d_val[i+2];
                            attr->cleanup_off  = cur.ts->d_off[i+2];
                            attr->cleanup_len  = cur.ts->d_len[i+2];
                        } else if ((h == H_MODE || h == H_PMODE) && attr &&
                                   i + 2 < cur.pos && cur.ts->d_kind[i+1] == TK_LPAREN && cur.ts->d_kind[i+2] == TK_IDENT) {
                            uint64_t mh = cur.ts->d_val[i+2];
                            if (mh == fnv1a_cstr("QI") || mh == fnv1a_cstr("__QI__")) attr->mode_bytes = 1;
                            else if (mh == fnv1a_cstr("HI") || mh == fnv1a_cstr("__HI__")) attr->mode_bytes = 2;
                            else if (mh == fnv1a_cstr("SI") || mh == fnv1a_cstr("__SI__")) attr->mode_bytes = 4;
                            else if (mh == fnv1a_cstr("DI") || mh == fnv1a_cstr("__DI__") || mh == fnv1a_cstr("word") || mh == fnv1a_cstr("__word__")) attr->mode_bytes = 8;
                        } else if ((h == H_ALIGNED || h == H_PALIGNED) &&
                                   i + 2 < cur.pos && cur.ts->d_kind[i+1] == TK_LPAREN) {
                            if (cur.ts->d_kind[i+2] == TK_INT && i + 3 < cur.pos && cur.ts->d_kind[i+3] == TK_RPAREN) {
                                uint16_t al = (uint16_t)cur.ts->d_val[i+2];
                                if (al > align_ov) align_ov = al;
                            } else {
                                TokCursor ac{cur.ts, i + 2, cur.pos, cur.dscr};
                                int64_t av = parse_const_expr(ac, env, 0);
                                if (av > 0 && av <= 4096 && (uint16_t)av > align_ov) align_ov = (uint16_t)av;
                            }
                        }
                    }
                }
            }
            continue;
        }
        if (k == TK_ALIGNAS) {
            cur.pos++;
            if (cur.kind() == TK_LPAREN) {
                cur.pos++;
                uint16_t al = (uint16_t)parse_const_expr(cur, env, 0);
                if (al > align_ov) align_ov = al;
                cur.match(TK_RPAREN);
            }
            continue;
        }
        if (k == TK_ASM) {
            cur.pos++;
            while (cur.kind() == TK_VOLATILE || cur.kind() == TK_CONST || cur.kind() == TK_INLINE || cur.kind() == TK_GOTO) cur.pos++;
            if (cur.kind() == TK_LPAREN) {
                if (cur.kind(1) == TK_STR) {
                    if (cur.kind(2) == TK_STR && env.synth_names) {
                        // Concatenate adjacent string literals: e.g. `asm("%" _ASM_DX)` -> `"%rdx"` (Linux get_user/put_user!)
                        uint32_t j = cur.pos + 1, tot = 0;
                        while (j < cur.end && cur.ts->d_kind[j] == TK_STR) {
                            uint32_t sl = cur.ts->d_len[j];
                            if (sl >= 2) tot += sl - 2;
                            j++;
                        }
                        uint32_t dst_off = tu_alloc_synth(env, tot + 1);
                        if (tot > 0 && dst_off != UINT32_MAX) {
                            uint32_t wp = dst_off;
                            for (uint32_t m = cur.pos + 1; m < j; m++) {
                                uint32_t so = cur.ts->d_off[m], sl = cur.ts->d_len[m];
                                if (sl >= 2) {
                                    for (uint32_t c = 0; c < sl - 2; c++) env.synth_names[wp++] = cur.ts->d_src[so + 1 + c];
                                }
                            }
                            env.synth_names[wp] = '\0';
                            uint32_t enc = 0x80000000u | dst_off;
                            if (asm_off && asm_len) { *asm_off = enc; *asm_len = tot; }
                            if (attr) { attr->asm_off = enc; attr->asm_len = tot; }
                        }
                    } else {
                        uint32_t soff = cur.tok_off(1);
                        uint32_t slen = cur.tok_len(1);
                        if (slen >= 2) {
                            if (asm_off && asm_len) { *asm_off = soff + 1; *asm_len = slen - 2; }
                            if (attr) { attr->asm_off = soff + 1; attr->asm_len = slen - 2; }
                        }
                    }
                }
                cur.skip_balanced(TK_LPAREN, TK_RPAREN);
            }
            continue;
        }
        break;
    }
}

// Check if current token starts a type specifier / qualifier / storage class
__device__ inline bool is_type_start(const TokCursor& cur, const TuEnv& env, const LocalTypedefTable* ltabs = nullptr) {
    uint8_t k = cur.kind();
    switch (k) {
        case TK_VOID: case TK_BOOL: case TK_CHAR_KW: case TK_SHORT: case TK_INT_KW:
        case TK_LONG: case TK_FLOAT_KW: case TK_DOUBLE: case TK_SIGNED: case TK_UNSIGNED:
        case TK_STRUCT: case TK_UNION: case TK_ENUM: case TK_CONST: case TK_VOLATILE:
        case TK_RESTRICT: case TK_STATIC: case TK_EXTERN: case TK_TYPEDEF: case TK_AUTO:
        case TK_REGISTER: case TK_INLINE: case TK_ATTRIBUTE: case TK_EXTENSION:
        case TK_TYPEOF: case TK_ALIGNAS: case TK_NORETURN: case TK_THREAD:
        case TK_BUILTIN_VA_LIST: case TK_INT128: case TK_FLOAT32: case TK_FLOAT64:
        case TK_FLOAT32X: case TK_FLOAT64X: case TK_COMPLEX:
            return true;
        case TK_IDENT: {
            uint64_t ih = cur.tok_val();
            if (ih == fnv1a_cstr("__seg_gs") || ih == fnv1a_cstr("__seg_fs")) return true;
            if (ltabs && ltabs->find(cur.ts->d_src, ih, cur.tok_str(), cur.tok_len()) >= 0) return true;
            uint32_t td_tid = 0;
            return tu_lookup_typedef_tid(env, cur.ts->d_src, ih, cur.tok_str(), cur.tok_len(), td_tid);
        }
        default:
            return false;
    }
}

static __device__ __noinline__ int64_t eval_const_expr_lt(
    TokCursor& cur, TuEnv& env, const LocalTypedefTable* ltabs, int depth);

// Resolve the type of a C expression inside typeof(expr) or sizeof(expr) / alignof(expr)
static __device__ __noinline__ uint32_t resolve_expr_type_id(
    TokCursor tc, TuEnv& env, const LocalTypedefTable* ltabs, int depth)
{
    if (depth > 24) return UINT32_MAX;
    uint32_t end_p = tc.end;
    if (is_type_start(tc, env, ltabs)) {
        uint32_t save_p = tc.pos;
        uint32_t ptid = parse_type_name(tc, env, depth + 1, ltabs);
        if (tc.pos == end_p) return ptid;
        tc.pos = save_p;
    }
    // Handle top-level ternary `cond ? e1 : e2` (e.g. `COMPAT_FLAGS(msg)` in Linux `net/socket.c` `__put_user`!)
    {
        int pd = 0, bd = 0, bkd = 0;
        uint32_t q_pos = UINT32_MAX, c_pos = UINT32_MAX;
        int q_nest = 0;
        for (uint32_t p = tc.pos; p < end_p; p++) {
            uint8_t k = __ldg(tc.kinds + p);
            if (k == TK_LPAREN) pd++;
            else if (k == TK_RPAREN) { if (pd > 0) pd--; }
            else if (k == TK_LBRACE) bd++;
            else if (k == TK_RBRACE) { if (bd > 0) bd--; }
            else if (k == TK_LBRACK) bkd++;
            else if (k == TK_RBRACK) { if (bkd > 0) bkd--; }
            else if (pd == 0 && bd == 0 && bkd == 0) {
                if (k == TK_QUEST) {
                    if (q_pos == UINT32_MAX) q_pos = p;
                    else q_nest++;
                } else if (k == TK_COLON && q_pos != UINT32_MAX) {
                    if (q_nest == 0) { c_pos = p; break; }
                    q_nest--;
                }
            }
        }
        if (q_pos != UINT32_MAX && c_pos != UINT32_MAX) {
            TokCursor b1{tc.ts, (q_pos + 1 < c_pos) ? (q_pos + 1) : tc.pos,
                                (q_pos + 1 < c_pos) ? c_pos : q_pos, tc.dscr};
            TokCursor b2{tc.ts, c_pos + 1, end_p, tc.dscr};
            uint32_t t1 = resolve_expr_type_id(b1, env, ltabs, depth + 1);
            uint32_t t2 = resolve_expr_type_id(b2, env, ltabs, depth + 1);
            if (t1 == UINT32_MAX) return t2;
            if (t2 == UINT32_MAX) return t1;
            const TypeRec& r1 = env.types[t1];
            const TypeRec& r2 = env.types[t2];
            if (r1.kind == TY_PTR && r2.kind != TY_PTR) return t1;
            if (r2.kind == TY_PTR && r1.kind != TY_PTR) return t2;
            if (r1.kind == TY_PTR && r2.kind == TY_PTR) {
                if (env.types[r1.base].kind == TY_VOID) return t2;
                return t1;
            }
            if (r2.size > r1.size) return t2;
            if (r1.size > r2.size) return t1;
            if (r2.is_unsigned && !r1.is_unsigned) return t2;
            return t1;
        }
    }
    uint8_t uop_stk[16]; // 0 = '*', 1 = '&' (applied right-to-left after postfix!)
    int uop_sp = 0;
    uint32_t res_tid = UINT32_MAX;
    while (tc.pos < end_p) {
        if (tc.kind() == TK_BUILTIN_CHOOSE_EXPR) {
            tc.pos++;
            if (tc.match(TK_LPAREN)) {
                int64_t cond = eval_const_expr_lt(tc, env, ltabs, depth + 1);
                tc.match(TK_COMMA);
                uint32_t e1_s = tc.pos;
                int pd = 0, bd = 0;
                while (tc.pos < end_p) {
                    uint8_t k = tc.kind();
                    if (k == TK_LPAREN) pd++;
                    else if (k == TK_RPAREN) { if (pd == 0) break; pd--; }
                    else if (k == TK_LBRACE) bd++;
                    else if (k == TK_RBRACE) { if (bd > 0) bd--; }
                    else if (k == TK_COMMA && pd == 0 && bd == 0) break;
                    tc.pos++;
                }
                uint32_t e1_e = tc.pos;
                tc.match(TK_COMMA);
                uint32_t e2_s = tc.pos;
                pd = 0; bd = 0;
                while (tc.pos < end_p) {
                    uint8_t k = tc.kind();
                    if (k == TK_LPAREN) pd++;
                    else if (k == TK_RPAREN) { if (pd == 0) break; pd--; }
                    else if (k == TK_LBRACE) bd++;
                    else if (k == TK_RBRACE) { if (bd > 0) bd--; }
                    tc.pos++;
                }
                uint32_t e2_e = tc.pos;
                TokCursor sub{tc.ts, cond ? e1_s : e2_s, cond ? e1_e : e2_e, tc.dscr};
                res_tid = resolve_expr_type_id(sub, env, ltabs, depth + 1);
            }
            break;
        }
        if (tc.kind() == TK_GENERIC) {
            // C11 `_Generic(ctrl, T1: e1, ..., default: ed)` -> resolve type of matching branch (e.g. `__unqual_scalar_typeof(*ptep)`!)
            tc.pos++;
            if (tc.match(TK_LPAREN)) {
                uint32_t ctrl_s = tc.pos;
                int pd = 0, bd = 0;
                while (tc.pos < end_p) {
                    uint8_t k = tc.kind();
                    if (k == TK_LPAREN) pd++;
                    else if (k == TK_RPAREN) { if (pd == 0) break; pd--; }
                    else if (k == TK_LBRACE) bd++;
                    else if (k == TK_RBRACE) { if (bd > 0) bd--; }
                    else if (k == TK_COMMA && pd == 0 && bd == 0) break;
                    tc.pos++;
                }
                uint32_t ctrl_e = tc.pos;
                TokCursor csub{tc.ts, ctrl_s, ctrl_e, tc.dscr};
                uint32_t ctrl_tid = resolve_expr_type_id(csub, env, ltabs, depth + 1);
                if (ctrl_tid != UINT32_MAX) ctrl_tid = ty_decay(env, ctrl_tid);
                tc.match(TK_COMMA);
                uint32_t matched_s = UINT32_MAX, matched_e = UINT32_MAX;
                uint32_t def_s = UINT32_MAX, def_e = UINT32_MAX;
                while (tc.pos < end_p && tc.kind() != TK_RPAREN) {
                    bool is_def = tc.match(TK_DEFAULT);
                    uint32_t cand_tid = TID_VOID;
                    if (!is_def) cand_tid = parse_type_name(tc, env, depth + 1, ltabs);
                    tc.match(TK_COLON);
                    uint32_t es = tc.pos;
                    pd = 0; bd = 0;
                    while (tc.pos < end_p) {
                        uint8_t k = tc.kind();
                        if (k == TK_LPAREN) pd++;
                        else if (k == TK_RPAREN) { if (pd == 0) break; pd--; }
                        else if (k == TK_LBRACE) bd++;
                        else if (k == TK_RBRACE) { if (bd > 0) bd--; }
                        else if (k == TK_COMMA && pd == 0 && bd == 0) break;
                        tc.pos++;
                    }
                    uint32_t ee = tc.pos;
                    if (is_def) { def_s = es; def_e = ee; }
                    else if (matched_s == UINT32_MAX && ctrl_tid != UINT32_MAX && ty_are_compatible(env, ctrl_tid, cand_tid)) {
                        matched_s = es; matched_e = ee;
                    }
                    if (!tc.match(TK_COMMA)) break;
                }
                uint32_t ps = (matched_s != UINT32_MAX) ? matched_s : def_s;
                uint32_t pe = (matched_s != UINT32_MAX) ? matched_e : def_e;
                if (ps != UINT32_MAX && ps < pe) {
                    TokCursor bsub{tc.ts, ps, pe, tc.dscr};
                    res_tid = resolve_expr_type_id(bsub, env, ltabs, depth + 1);
                }
            }
            break;
        }
        if (tc.kind() == TK_LPAREN) {
            TokCursor pr{tc.ts, tc.pos + 1, end_p, tc.dscr};
            if (is_type_start(pr, env, ltabs)) {
                tc.pos++;
                res_tid = parse_type_name(tc, env, depth + 1, ltabs);
                tc.match(TK_RPAREN);
                // Handle compound literal `(T){ ... }` or cast `(T)expr`
                if (tc.pos < end_p && tc.kind() == TK_LBRACE) {
                    tc.skip_balanced(TK_LBRACE, TK_RBRACE);
                } else {
                    break;
                }
            } else {
                // Grouping parens `(subexpr)`: recursively resolve inner type FIRST so inner `&`/`*` bind to inner expr,
                // NOT outer postfix `->field` (fixes `typeof((&(p)->thread_info)->cpu)` in Linux `set_task_cpu`!)
                uint32_t sub_s = tc.pos + 1;
                tc.skip_balanced(TK_LPAREN, TK_RPAREN);
                uint32_t sub_e = (tc.pos > sub_s) ? (tc.pos - 1) : sub_s;
                TokCursor gsub{tc.ts, sub_s, sub_e, tc.dscr};
                res_tid = resolve_expr_type_id(gsub, env, ltabs, depth + 1);
            }
            break;
        }
        if (tc.kind() == TK_STAR) { if (uop_sp < 16) uop_stk[uop_sp++] = 0; tc.pos++; continue; }
        if (tc.kind() == TK_AMP)  { if (uop_sp < 16) uop_stk[uop_sp++] = 1; tc.pos++; continue; }
        if (tc.kind() == TK_EXTENSION || tc.kind() == TK_PLUS || tc.kind() == TK_MINUS || tc.kind() == TK_TILDE) {
            tc.pos++; continue;
        }
        if (tc.kind() == TK_IDENT) {
            uint64_t h = tc.tok_val();
            const char* nm = tc.tok_str();
            uint32_t nl = tc.tok_len();
            tc.pos++;
            if (ltabs) {
                int32_t li = ltabs->find_local_var(tc.src, h, nm, nl);
                if (li >= 0) res_tid = ltabs->locals[li].type_id;
            }
            if (res_tid == UINT32_MAX) {
                int32_t sid = tu_find_sym(env, tc.src, env.sym_hash, h, nm, nl);
                if (sid >= 0) {
                    res_tid = env.syms[sid].type_id;
                    if (res_tid == UINT32_MAX && env.syms[sid].kind == SYM_FUNC && tc.dscr) {
                        DeclScratchHdr* dsh = (DeclScratchHdr*)tc.dscr;
                        if (dsh->deferred_arr) {
                            uint32_t didx = (uint32_t)env.syms[sid].val;
                            const DeferredFuncDecl& df = dsh->deferred_arr[didx];
                            FuncParamRec local_fp[24];
                            DeclScratchHdr fdsh{};
                            fdsh.pbuf         = dsh->pbuf ? dsh->pbuf : local_fp;
                            fdsh.param_cap    = dsh->pbuf ? dsh->param_cap : 24u;
                            fdsh.param_sp     = dsh->pbuf ? dsh->param_sp : 0u;
                            fdsh.fbuf         = dsh->fbuf;
                            fdsh.field_cap    = dsh->field_cap;
                            fdsh.field_sp     = dsh->field_sp;
                            fdsh.deferred_arr = dsh->deferred_arr;
                            fdsh.deferred_structs     = dsh->deferred_structs;
                            fdsh.deferred_struct_cnt  = dsh->deferred_struct_cnt;
                            fdsh.max_deferred_structs = dsh->max_deferred_structs;
                            fdsh.cur_tu_id    = dsh->cur_tu_id;
                            fdsh.is_hdr_only  = 1u;
                            TokCursor fcur{tc.ts, df.start_pos, df.end_pos, &fdsh};
                            uint16_t ff = 0, fa = 0;
                            DeclAttrInfo fa_info{};
                            uint32_t fbase = parse_type_specifiers(fcur, env, ff, fa, depth + 1, nullptr, &fa_info);
                            uint32_t fnt = UINT32_MAX;
                            uint32_t ftid = parse_declarator(fcur, env, fbase, fnt, false, depth + 1);
                            env.syms[sid].type_id = ftid;
                            tu_hot_update_sym(env, env.syms[sid].name_hash, env.syms[sid].name_len, sid, SYM_FUNC, ftid);
                            res_tid = ftid;
                        }
                    }
                }
            }
            break;
        }
        if (tc.kind() == TK_INT) {
            uint16_t fl = tc.tok_flags();
            res_tid = (fl & (TF_LONG | TF_LLONG)) ? ((fl & TF_UNSIGNED) ? TID_U64 : TID_I64)
                                                  : ((fl & TF_UNSIGNED) ? TID_U32 : TID_I32);
            tc.pos++;
            break;
        }
        if (tc.kind() == TK_CHAR) { res_tid = TID_I32; tc.pos++; break; }
        if (tc.kind() == TK_STR) {
            uint32_t sz = 1;
            bool is_w = (tc.tok_flags() & TF_WIDE) != 0;
            while (tc.pos < end_p && tc.kind() == TK_STR) {
                const char* s = tc.tok_str();
                uint32_t l = tc.tok_len();
                uint32_t i = (tc.tok_flags() & TF_WIDE) ? 2 : 1;
                uint32_t e = (l > 0) ? (l - 1) : 0;
                while (i < e) {
                    if (s[i] == '\\') { i++; decode_escape_char(s, i, e); }
                    else i++;
                    sz++;
                }
                tc.pos++;
            }
            res_tid = tu_make_array(env, is_w ? TID_I32 : TID_I8, sz, true);
            break;
        }
        break;
    }
    // Shared postfix chain (`.`, `->`, `[]`, `()`) applied to primary (ident, grouped expr, compound literal, etc.)
    while (res_tid != UINT32_MAX && tc.pos < end_p) {
        if (tc.kind() == TK_DOT || tc.kind() == TK_ARROW) {
            bool is_arr = (tc.kind() == TK_ARROW);
            tc.pos++;
            if (is_arr && (env.types[res_tid].kind == TY_PTR || env.types[res_tid].kind == TY_ARRAY)) {
                res_tid = env.types[res_tid].base;
            }
            if (tc.kind() == TK_IDENT) {
                ensure_type_complete(env, tc.ts, res_tid, tc.dscr, 0);
                FieldRec f{}; uint32_t ex = 0;
                if (tu_find_field(env, tc.src, res_tid, tc.tok_val(), tc.tok_str(), tc.tok_len(), f, ex)) {
                    res_tid = f.type_id;
                }
                tc.pos++;
            }
        } else if (tc.kind() == TK_LBRACK) {
            tc.skip_balanced(TK_LBRACK, TK_RBRACK);
            if (env.types[res_tid].kind == TY_PTR || env.types[res_tid].kind == TY_ARRAY) {
                res_tid = env.types[res_tid].base;
            }
        } else if (tc.kind() == TK_LPAREN) {
            tc.skip_balanced(TK_LPAREN, TK_RPAREN);
            if (env.types[res_tid].kind == TY_PTR && env.types[env.types[res_tid].base].kind == TY_FUNC) {
                res_tid = env.types[env.types[res_tid].base].base;
            } else if (env.types[res_tid].kind == TY_FUNC) {
                res_tid = env.types[res_tid].base;
            }
        } else break;
    }
    if (res_tid == UINT32_MAX) return UINT32_MAX;
    for (int u = uop_sp - 1; u >= 0; u--) {
        if (uop_stk[u] == 0) {
            if (env.types[res_tid].kind == TY_PTR || env.types[res_tid].kind == TY_ARRAY) {
                res_tid = env.types[res_tid].base;
            }
        } else {
            res_tid = tu_make_ptr(env, res_tid);
        }
    }
    // Array-to-pointer decay on pointer arithmetic (e.g. `__typeof__((mib->mibs) + 0)` in Linux `SNMP_UPD_PO_STATS`!)
    if (tc.pos < end_p && (tc.kind() == TK_PLUS || tc.kind() == TK_MINUS) && env.types[res_tid].kind == TY_ARRAY) {
        res_tid = tu_make_ptr(env, env.types[res_tid].base);
    }
    return res_tid;
}

