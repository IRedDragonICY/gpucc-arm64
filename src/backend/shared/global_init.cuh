#pragma once
#include "backend/shared/c_type_parser.cuh"

static __device__ __noinline__ void emit_global_init(
    TokCursor& cur, TuEnv& env, uint32_t data_off, uint32_t tid, int depth,
    uint8_t target_sec = SEC_DATA, const LocalTypedefTable* ltabs = nullptr, bool to_rodata = false);
__device__ inline uint32_t count_init_array_len(TokCursor cur, TuEnv& env, uint32_t elem_tid = UINT32_MAX);

// ============================================================
// Global Constant / Aggregate / Designated Initializer Emitter (.data / .rodata / .rela.data)
// ============================================================
struct GlobalInitVal {
    int64_t  ival;
    double   fval;
    bool     is_float;
    bool     has_reloc;
    uint32_t reloc_target;
    uint8_t  reloc_tkind;
};

enum StrLitKind : uint8_t {
    SLK_NARROW = 0,
    SLK_UTF8   = 1,
    SLK_CHAR16 = 2,
    SLK_CHAR32 = 3,
    SLK_WIDE   = 4
};

__device__ __forceinline__ StrLitKind tok_str_seq_kind(const TokCursor& cur) {
    uint32_t p = cur.pos;
    StrLitKind k = SLK_NARROW;
    while (p < cur.end && __ldg(cur.kinds + p) == TK_STR) {
        uint16_t fl = cur.ts->d_flags ? __ldg(cur.ts->d_flags + p) : 0u;
        if (fl & TF_CHAR32) return SLK_CHAR32;
        if (fl & TF_WIDE)   k = SLK_WIDE;
        else if ((fl & TF_CHAR16) && k != SLK_WIDE) k = SLK_CHAR16;
        else if ((fl & TF_UTF8) && k == SLK_NARROW) k = SLK_UTF8;
        p++;
    }
    return k;
}

__device__ __forceinline__ bool tok_str_seq_is_wide(const TokCursor& cur) {
    StrLitKind k = tok_str_seq_kind(cur);
    return k == SLK_WIDE || k == SLK_CHAR32;
}

__device__ __forceinline__ void emit_utf8_cp(uint32_t cp, uint8_t* dst, uint32_t& w, uint32_t max_w, uint32_t base_off, uint32_t cap) {
    auto put = [&](uint8_t b) {
        if (w < max_w && base_off + w < cap) dst[base_off + w] = b;
        w++;
    };
    if (cp <= 0x7Fu) {
        put((uint8_t)cp);
    } else if (cp <= 0x7FFu) {
        put((uint8_t)(0xC0u | (cp >> 6)));
        put((uint8_t)(0x80u | (cp & 0x3Fu)));
    } else if (cp <= 0xFFFFu) {
        put((uint8_t)(0xE0u | (cp >> 12)));
        put((uint8_t)(0x80u | ((cp >> 6) & 0x3Fu)));
        put((uint8_t)(0x80u | (cp & 0x3Fu)));
    } else if (cp <= 0x10FFFFu) {
        put((uint8_t)(0xF0u | (cp >> 18)));
        put((uint8_t)(0x80u | ((cp >> 12) & 0x3Fu)));
        put((uint8_t)(0x80u | ((cp >> 6) & 0x3Fu)));
        put((uint8_t)(0x80u | (cp & 0x3Fu)));
    }
}

__device__ inline uint32_t emit_char16_string_to_rodata(TokCursor& cur, TuEnv& env, uint32_t& out_u16_len) {
    uint32_t save = cur.pos;
    uint32_t total = 0;
    while (cur.kind() == TK_STR) {
        const char* s = cur.tok_str();
        uint32_t l = cur.tok_len();
        uint32_t i = str_lit_prefix_len(s, l, cur.tok_flags());
        uint32_t end = (l > 0) ? (l - 1) : 0;
        while (i < end) {
            uint32_t cp = (uint32_t)decode_utf8_or_escape(s, i, end, true);
            total += (cp > 0xFFFFu) ? 2u : 1u;
        }
        cur.pos++;
    }
    uint32_t off = tu_alloc_rodata(env, (total + 1u) * 2u, 2u);
    cur.pos = save;
    uint32_t w = 0;
    while (cur.kind() == TK_STR) {
        const char* s = cur.tok_str();
        uint32_t l = cur.tok_len();
        uint32_t i = str_lit_prefix_len(s, l, cur.tok_flags());
        uint32_t end = (l > 0) ? (l - 1) : 0;
        while (i < end) {
            uint32_t cp = (uint32_t)decode_utf8_or_escape(s, i, end, true);
            if (cp > 0xFFFFu && cp <= 0x10FFFFu) {
                uint32_t v = cp - 0x10000u;
                uint16_t hi = (uint16_t)(0xD800u | (v >> 10));
                uint16_t lo = (uint16_t)(0xDC00u | (v & 0x3FFu));
                if (off + w * 2u + 2u <= env.rodata_cap) memcpy(env.rodata + off + w * 2u, &hi, 2u);
                w++;
                if (off + w * 2u + 2u <= env.rodata_cap) memcpy(env.rodata + off + w * 2u, &lo, 2u);
                w++;
            } else {
                uint16_t u16 = (uint16_t)cp;
                if (off + w * 2u + 2u <= env.rodata_cap) memcpy(env.rodata + off + w * 2u, &u16, 2u);
                w++;
            }
        }
        cur.pos++;
    }
    uint16_t nul = 0;
    if (off + w * 2u + 2u <= env.rodata_cap) memcpy(env.rodata + off + w * 2u, &nul, 2u);
    out_u16_len = total + 1u;
    return off;
}

__device__ inline uint32_t emit_wide_string_to_rodata(TokCursor& cur, TuEnv& env, uint32_t& out_wchar_len) {
    uint32_t save = cur.pos;
    uint32_t total = 0;
    while (cur.kind() == TK_STR) {
        const char* s = cur.tok_str();
        uint32_t l = cur.tok_len();
        uint32_t i = str_lit_prefix_len(s, l, cur.tok_flags());
        uint32_t end = (l > 0) ? (l - 1) : 0;
        while (i < end) {
            decode_utf8_or_escape(s, i, end, true);
            total++;
        }
        cur.pos++;
    }
    uint32_t off = tu_alloc_rodata(env, (total + 1) * 4u, 4u);
    cur.pos = save;
    uint32_t w = 0;
    while (cur.kind() == TK_STR) {
        const char* s = cur.tok_str();
        uint32_t l = cur.tok_len();
        uint32_t i = str_lit_prefix_len(s, l, cur.tok_flags());
        uint32_t end = (l > 0) ? (l - 1) : 0;
        while (i < end) {
            int32_t cp = decode_utf8_or_escape(s, i, end, true);
            if (off + w * 4u + 4u <= env.rodata_cap) {
                memcpy(env.rodata + off + w * 4u, &cp, 4u);
            }
            w++;
        }
        cur.pos++;
    }
    int32_t nul = 0;
    if (off + w * 4u + 4u <= env.rodata_cap) memcpy(env.rodata + off + w * 4u, &nul, 4u);
    out_wchar_len = total + 1;
    return off;
}

__device__ inline uint32_t emit_string_to_rodata(TokCursor& cur, TuEnv& env, uint32_t& out_str_len) {
    // Handles adjacent C99/C11/C23 string literal concatenation: "hello " "world", u8"..."
    uint32_t save = cur.pos;
    uint32_t total = 0;
    while (cur.kind() == TK_STR) {
        const char* s = cur.tok_str();
        uint32_t l = cur.tok_len();
        uint32_t i = str_lit_prefix_len(s, l, cur.tok_flags());
        uint32_t end = (l > 0) ? (l - 1) : 0;
        while (i < end) {
            if (s[i] == '\\') {
                i++;
                if (i < end && (s[i] == 'u' || s[i] == 'U')) {
                    uint32_t cp = (uint32_t)decode_escape_char(s, i, end);
                    total += (cp <= 0x7Fu) ? 1u : ((cp <= 0x7FFu) ? 2u : ((cp <= 0xFFFFu) ? 3u : 4u));
                } else {
                    decode_escape_char(s, i, end);
                    total++;
                }
            } else { i++; total++; }
        }
        cur.pos++;
    }
    uint32_t off = tu_alloc_rodata(env, total + 1, 1);
    cur.pos = save;
    uint32_t w = 0;
    while (cur.kind() == TK_STR) {
        const char* s = cur.tok_str();
        uint32_t l = cur.tok_len();
        uint32_t i = str_lit_prefix_len(s, l, cur.tok_flags());
        uint32_t end = (l > 0) ? (l - 1) : 0;
        while (i < end) {
            if (s[i] == '\\') {
                i++;
                if (i < end && (s[i] == 'u' || s[i] == 'U')) {
                    uint32_t cp = (uint32_t)decode_escape_char(s, i, end);
                    emit_utf8_cp(cp, env.rodata, w, total, off, env.rodata_cap);
                } else {
                    int ch = decode_escape_char(s, i, end);
                    if (off + w < env.rodata_cap) env.rodata[off + w] = (uint8_t)ch;
                    w++;
                }
            } else {
                if (off + w < env.rodata_cap) env.rodata[off + w] = (uint8_t)s[i];
                i++; w++;
            }
        }
        cur.pos++;
    }
    if (off + w < env.rodata_cap) env.rodata[off + w] = 0;
    out_str_len = total + 1;
    return off;
}

__device__ inline bool expr_has_float_tok(const TokCursor& cur, const TuEnv* env = nullptr) {
    const uint8_t* kinds = cur.kinds;
    uint32_t p = cur.pos;
    uint32_t lim = (p + 512u < cur.end) ? (p + 512u) : cur.end;
    int pd = 0, bd = 0, sd = 0;
    while (p < lim) {
        uint8_t k = __ldg(kinds + p);
        if (k == TK_FLOAT || k == TK_FLOAT_KW || k == TK_DOUBLE ||
            k == TK_FLOAT32 || k == TK_FLOAT64 || k == TK_FLOAT32X || k == TK_FLOAT64X ||
            k == TK_BUILTIN_INF || k == TK_BUILTIN_NAN) {
            return true;
        }
        if (k == TK_IDENT && env && !(p + 1u < lim && __ldg(kinds + p + 1u) == TK_LPAREN)) {
            int32_t csid = tu_find_sym(*env, cur.src, env->sym_hash, __ldg(cur.vals + p),
                                       cur.src + __ldg(cur.offs + p), __ldg(cur.lens + p));
            if (csid >= 0 && env->syms[csid].kind == SYM_VAR &&
                (env->syms[csid].sym_flags & SYMF_CONSTEXPR) &&
                env->syms[csid].type_id < env->max_types &&
                ty_is_float(env->types[env->syms[csid].type_id])) {
                return true;
            }
        }
        if (k == TK_IDENT && p + 1u < lim && __ldg(kinds + p + 1u) == TK_LPAREN) {
            uint64_t h = __ldg(cur.vals + p);
            if (h == fnv1a_cstr("__builtin_inf") || h == fnv1a_cstr("__builtin_inff") ||
                h == fnv1a_cstr("__builtin_infl") || h == fnv1a_cstr("__builtin_huge_val") ||
                h == fnv1a_cstr("__builtin_huge_valf") || h == fnv1a_cstr("__builtin_huge_vall") ||
                h == fnv1a_cstr("__builtin_nan") || h == fnv1a_cstr("__builtin_nanf") ||
                h == fnv1a_cstr("__builtin_nanl") || h == fnv1a_cstr("__builtin_nans") ||
                h == fnv1a_cstr("__builtin_nansf") || h == fnv1a_cstr("__builtin_nansl") ||
                h == fnv1a_cstr("__builtin_fabs") || h == fnv1a_cstr("__builtin_fabsf") ||
                h == fnv1a_cstr("__builtin_fabsl") || h == fnv1a_cstr("__builtin_copysign") ||
                h == fnv1a_cstr("__builtin_copysignf") || h == fnv1a_cstr("__builtin_copysignl")) {
                return true;
            }
        }
        if (k == TK_LPAREN) pd++;
        else if (k == TK_RPAREN) { if (pd == 0) break; pd--; }
        else if (k == TK_LBRACE) bd++;
        else if (k == TK_RBRACE) { if (bd == 0) break; bd--; }
        else if (k == TK_LBRACK) sd++;
        else if (k == TK_RBRACK) { if (sd == 0) break; sd--; }
        else if (pd == 0 && bd == 0 && sd == 0 && (k == TK_COMMA || k == TK_SEMI || k == TK_EOF)) break;
        p++;
    }
    return false;
}

static __device__ __noinline__ GlobalInitVal eval_global_scalar_init(TokCursor& cur, TuEnv& env, int depth, const LocalTypedefTable* ltabs = nullptr) {
    GlobalInitVal res{};
    if (depth > 20) return res;

    // Strip leading casts like (void*)0 or (const char*)"foo" or ((void *)&sysctl_vals[1]) AND grouping parens!
    uint32_t outer_save = cur.pos;
    int outer_parens = 0;
    uint32_t outer_cast_tid = UINT32_MAX;
    while (cur.kind() == TK_LPAREN) {
        TokCursor probe{cur.ts, cur.pos + 1, cur.end};
        if (is_type_start(probe, env, ltabs)) {
            cur.pos++;
            uint32_t ctid = parse_type_name(cur, env, depth + 1, ltabs);
            cur.match(TK_RPAREN);
            if (outer_parens == 0) outer_cast_tid = ctid;
            continue;
        }
        cur.pos++;
        outer_parens++;
    }

    if (cur.kind() == TK_STR) {
        uint32_t slen = 0;
        StrLitKind slk = tok_str_seq_kind(cur);
        uint32_t roff = (slk == SLK_WIDE || slk == SLK_CHAR32) ? emit_wide_string_to_rodata(cur, env, slen)
                      : (slk == SLK_CHAR16)                    ? emit_char16_string_to_rodata(cur, env, slen)
                                                               : emit_string_to_rodata(cur, env, slen);
        res.has_reloc = true;
        res.reloc_target = roff;
        res.reloc_tkind = REL_RODATA;
        uint32_t esz = (slk == SLK_WIDE || slk == SLK_CHAR32) ? 4u : ((slk == SLK_CHAR16) ? 2u : 1u);
        int64_t add = 0;
        while (outer_parens > 0) {
            if (cur.match(TK_RPAREN)) { outer_parens--; continue; }
            if (cur.match(TK_PLUS)) { add += parse_const_expr(cur, env, depth + 1) * (int64_t)esz; continue; }
            if (cur.match(TK_MINUS)) { add -= parse_const_expr(cur, env, depth + 1) * (int64_t)esz; continue; }
            break;
        }
        if (cur.match(TK_PLUS)) add += parse_const_expr(cur, env, depth + 1) * (int64_t)esz;
        else if (cur.match(TK_MINUS)) add -= parse_const_expr(cur, env, depth + 1) * (int64_t)esz;
        res.ival = add;
        return res;
    }
    if (cur.kind() == TK_AMP || cur.kind() == TK_IDENT) {
        bool had_amp = (cur.kind() == TK_AMP);
        uint32_t save = cur.pos;
        int inner_parens = 0;
        bool pending_inner_amp = false;
        if (had_amp) {
            cur.pos++;
            while (cur.kind() == TK_LPAREN || (inner_parens > 0 && cur.kind() == TK_AMP)) {
                if (cur.kind() == TK_AMP) {
                    pending_inner_amp = true;
                    cur.pos++;
                    continue;
                }
                TokCursor tp{cur.ts, cur.pos + 1, cur.end, cur.dscr};
                if (is_type_start(tp, env, ltabs)) {
                    TokCursor pr = tp;
                    uint32_t clit_tid = parse_type_name(pr, env, depth + 1, ltabs);
                    if (pr.match(TK_RPAREN)) {
                        if (pr.kind() == TK_LBRACE) {
                            // File-scope compound literal address: `&(struct T){ ... }`!
                            cur.pos = pr.pos;
                            if (env.types[clit_tid].kind == TY_ARRAY && !env.types[clit_tid].is_complete) {
                                uint32_t cnt = count_init_array_len(cur, env, env.types[clit_tid].base);
                                clit_tid = tu_make_array(env, env.types[clit_tid].base, cnt, true);
                            }
                            ensure_type_complete(env, cur.ts, clit_tid, cur.dscr, 0);
                            const TypeRec& ct = env.types[clit_tid];
                            uint32_t csz = ct.size ? ct.size : 8;
                            uint32_t cal = ct.align ? ct.align : 8;
                            uint32_t anon_off = tu_alloc_data(env, csz, cal);
                            emit_global_init(cur, env, anon_off, clit_tid, depth + 1, SEC_DATA, ltabs);
                            while (inner_parens > 0 && cur.match(TK_RPAREN)) inner_parens--;
                            while (outer_parens > 0 && cur.match(TK_RPAREN)) outer_parens--;
                            res.has_reloc = true;
                            res.reloc_target = anon_off;
                            res.reloc_tkind = REL_DATA;
                            res.ival = 0;
                            return res;
                        }
                        if (env.types[clit_tid].kind == TY_PTR) {
                            // Classic C offsetof idiom in global initializers: `&((struct T *)0)->field[idx]`!
                            int64_t base_addr = parse_const_expr(pr, env, depth + 1);
                            int rem_in = inner_parens;
                            while (rem_in > 0 && pr.kind() == TK_RPAREN && pr.kind(1) != TK_COMMA && pr.kind(1) != TK_RBRACE) {
                                pr.pos++; rem_in--;
                                if (pr.kind() == TK_ARROW) break;
                            }
                            if (pr.match(TK_ARROW)) {
                                uint32_t ctid = env.types[clit_tid].base;
                                int64_t off = base_addr;
                                while (pr.pos < pr.end) {
                                    if (pr.kind() == TK_IDENT) {
                                        ensure_type_complete(env, cur.ts, ctid, cur.dscr, 0);
                                        FieldRec f{}; uint32_t ex = 0;
                                        if (tu_find_field(env, cur.ts->d_src, ctid, pr.tok_val(), pr.tok_str(), pr.tok_len(), f, ex)) {
                                            off += (int64_t)(f.offset + ex);
                                            ctid = f.type_id;
                                        }
                                        pr.pos++;
                                    } else if (pr.match(TK_DOT)) {
                                        continue;
                                    } else if (pr.match(TK_LBRACK)) {
                                        int64_t idx = parse_const_expr(pr, env, depth + 1);
                                        pr.match(TK_RBRACK);
                                        if (env.types[ctid].kind == TY_ARRAY || env.types[ctid].kind == TY_PTR) {
                                            ctid = env.types[ctid].base;
                                            ensure_type_complete(env, cur.ts, ctid, cur.dscr, 0);
                                            uint32_t esz = env.types[ctid].size;
                                            off += idx * (int64_t)esz;
                                        } else {
                                            off += idx;
                                        }
                                    } else break;
                                }
                                cur.pos = pr.pos;
                                inner_parens = rem_in;
                                while (inner_parens > 0 && cur.match(TK_RPAREN)) inner_parens--;
                                while (outer_parens > 0 && cur.match(TK_RPAREN)) outer_parens--;
                                res.has_reloc = false;
                                res.ival = off;
                                return res;
                            }
                        }
                    }
                }
                cur.pos++; inner_parens++;
            }
            // Handle `&("X"[idx])`, `&"X"[idx]`, and wide/UTF `&L/u/U"X"[idx]`!
            if (cur.kind() == TK_STR) {
                uint32_t slen = 0;
                StrLitKind slk = tok_str_seq_kind(cur);
                uint32_t roff = (slk == SLK_WIDE || slk == SLK_CHAR32) ? emit_wide_string_to_rodata(cur, env, slen)
                              : (slk == SLK_CHAR16)                    ? emit_char16_string_to_rodata(cur, env, slen)
                                                                       : emit_string_to_rodata(cur, env, slen);
                uint32_t esz = (slk == SLK_WIDE || slk == SLK_CHAR32) ? 4u : ((slk == SLK_CHAR16) ? 2u : 1u);
                int64_t add = 0;
                while (cur.pos < cur.end) {
                    if (inner_parens > 0 && cur.match(TK_RPAREN)) { inner_parens--; continue; }
                    if (cur.match(TK_LBRACK)) {
                        int64_t idx = parse_const_expr(cur, env, depth + 1);
                        cur.match(TK_RBRACK);
                        add += idx * (int64_t)esz;
                        continue;
                    }
                    break;
                }
                while (inner_parens > 0 && cur.match(TK_RPAREN)) inner_parens--;
                while (outer_parens > 0 && cur.match(TK_RPAREN)) outer_parens--;
                if (cur.match(TK_PLUS)) add += parse_const_expr(cur, env, depth + 1) * (int64_t)esz;
                else if (cur.match(TK_MINUS)) add -= parse_const_expr(cur, env, depth + 1) * (int64_t)esz;
                res.has_reloc = true;
                res.reloc_target = roff;
                res.reloc_tkind = REL_RODATA;
                res.ival = add;
                return res;
            }
        }
        // Also handle `&(const_expr + sym)->field` (reversed pointer addition inside parens)!
        int64_t pre_add_elems = 0;
        bool has_pre_add = false;
        if (had_amp && inner_parens > 0 && cur.kind() != TK_IDENT) {
            int pd = 0;
            uint32_t plus_pos = UINT32_MAX;
            uint32_t lim = (cur.pos + 64u < cur.end) ? (cur.pos + 64u) : cur.end;
            for (uint32_t q = cur.pos; q < lim; q++) {
                uint8_t qk = __ldg(cur.kinds + q);
                if (qk == TK_LPAREN) pd++;
                else if (qk == TK_RPAREN) { if (pd == 0) break; pd--; }
                else if (pd == 0 && qk == TK_PLUS && q + 1u < lim && __ldg(cur.kinds + q + 1u) == TK_IDENT) {
                    plus_pos = q; break;
                }
            }
            if (plus_pos != UINT32_MAX && plus_pos > cur.pos) {
                TokCursor pre_cur{cur.ts, cur.pos, plus_pos, cur.dscr};
                pre_add_elems = parse_const_expr(pre_cur, env, depth + 1);
                cur.pos = plus_pos + 1u;
                has_pre_add = true;
            }
        }
        if (cur.kind() == TK_IDENT) {
            int32_t sid = -1;
            if (ltabs) {
                int32_t li = ltabs->find_local_var(cur.ts->d_src, cur.tok_val(), cur.tok_str(), cur.tok_len());
                if (li >= 0 && ltabs->locals[li].kind == 1) sid = ltabs->locals[li].rbp_off;
            }
            if (sid < 0) sid = tu_find_sym(env, cur.ts->d_src, env.sym_hash, cur.tok_val(), cur.tok_str(), cur.tok_len());
            if (sid >= 0 && (env.syms[sid].kind == SYM_VAR || env.syms[sid].kind == SYM_FUNC)) {
                uint32_t sym_ctid = env.syms[sid].type_id;
                uint8_t  sym_ck   = (sym_ctid < env.max_types) ? env.types[sym_ctid].kind : TY_VOID;
                // A function call `fn(...)` is NEVER a compile-time constant!
                bool is_fn_call = (!had_amp && cur.kind(1) == TK_LPAREN);
                // Without `&`, a SYM_VAR is ONLY a compile-time address constant if it is an array/func
                // OR a `.field` chain ending in an array (e.g. `s.arr`)!
                bool var_addr_ok = had_amp || (env.syms[sid].kind == SYM_FUNC) || (sym_ck == TY_ARRAY) || (sym_ck == TY_FUNC);
                if (!var_addr_ok && !is_fn_call && cur.kind(1) == TK_DOT) {
                    // Peek ahead along `.field` / `[idx]` to see if it ends in TY_ARRAY!
                    uint32_t ptid = sym_ctid;
                    TokCursor pr{cur.ts, cur.pos + 1u, cur.end, cur.dscr};
                    while (pr.pos < pr.end) {
                        if (pr.match(TK_DOT) && pr.kind() == TK_IDENT) {
                            ensure_type_complete(env, cur.ts, ptid, cur.dscr, 0);
                            FieldRec f{}; uint32_t ex = 0;
                            if (tu_find_field(env, cur.ts->d_src, ptid, pr.tok_val(), pr.tok_str(), pr.tok_len(), f, ex)) {
                                ptid = f.type_id;
                            } else break;
                            pr.pos++;
                        } else if (pr.match(TK_LBRACK)) {
                            pr.skip_balanced(TK_LBRACK, TK_RBRACK);
                            if (ptid < env.max_types && (env.types[ptid].kind == TY_ARRAY || env.types[ptid].kind == TY_PTR)) {
                                ptid = env.types[ptid].base;
                            }
                        } else break;
                    }
                    if (ptid < env.max_types && env.types[ptid].kind == TY_ARRAY) var_addr_ok = true;
                }
                if (!is_fn_call && var_addr_ok) {
                cur.pos++;
                res.has_reloc = true;
                res.reloc_target = (uint32_t)sid;
                res.reloc_tkind = REL_SYM;
                int64_t add = 0;
                // Handle &(n).entry, &((n).work).entry, &(s.field), &arr[idx], &((arr + 1)->field), &(&(arr[i]))->field, or sym + N!
                uint32_t ctid = env.syms[sid].type_id;
                if (ctid >= env.max_types) ctid = TID_VOIDPTR;
                if (has_pre_add) {
                    uint32_t scale = 1;
                    if (env.types[ctid].kind == TY_ARRAY || env.types[ctid].kind == TY_PTR) {
                        uint32_t bt = env.types[ctid].base;
                        ensure_type_complete(env, cur.ts, bt, cur.dscr, 0);
                        scale = env.types[bt].size ? env.types[bt].size : 1;
                        if (env.types[ctid].kind == TY_ARRAY) ctid = tu_make_ptr(env, bt);
                    }
                    add += pre_add_elems * (int64_t)scale;
                }
                while (cur.pos < cur.end) {
                    if (inner_parens > 0 && cur.match(TK_RPAREN)) {
                        inner_parens--;
                        continue;
                    }
                    if (cur.match(TK_LBRACK)) {
                        int64_t idx = parse_const_expr(cur, env, depth + 1);
                        cur.match(TK_RBRACK);
                        uint32_t esz = 1;
                        if (env.types[ctid].kind == TY_ARRAY || env.types[ctid].kind == TY_PTR) {
                            ctid = env.types[ctid].base;
                            ensure_type_complete(env, cur.ts, ctid, cur.dscr, 0);
                            esz = env.types[ctid].size ? env.types[ctid].size : 1;
                        }
                        add += idx * (int64_t)esz;
                    } else if (cur.match(TK_DOT) && cur.kind() == TK_IDENT) {
                        ensure_type_complete(env, cur.ts, ctid, cur.dscr, 0);
                        FieldRec f{}; uint32_t ex = 0;
                        if (tu_find_field(env, cur.ts->d_src, ctid, cur.tok_val(), cur.tok_str(), cur.tok_len(), f, ex)) {
                            add += (int64_t)(f.offset + ex);
                            ctid = f.type_id;
                        }
                        cur.pos++;
                    } else if (cur.match(TK_ARROW) && cur.kind() == TK_IDENT) {
                        if (pending_inner_amp) {
                            pending_inner_amp = false;
                        } else if (env.types[ctid].kind == TY_PTR || env.types[ctid].kind == TY_ARRAY) {
                            ctid = env.types[ctid].base;
                        }
                        ensure_type_complete(env, cur.ts, ctid, cur.dscr, 0);
                        FieldRec f{}; uint32_t ex = 0;
                        if (tu_find_field(env, cur.ts->d_src, ctid, cur.tok_val(), cur.tok_str(), cur.tok_len(), f, ex)) {
                            add += (int64_t)(f.offset + ex);
                            ctid = f.type_id;
                        }
                        cur.pos++;
                    } else if (inner_parens > 0 && (cur.kind() == TK_PLUS || cur.kind() == TK_MINUS)) {
                        bool is_sub = (cur.kind() == TK_MINUS);
                        cur.pos++;
                        int64_t n = parse_const_expr(cur, env, depth + 1);
                        uint32_t scale = 1;
                        if (pending_inner_amp) {
                            ensure_type_complete(env, cur.ts, ctid, cur.dscr, 0);
                            scale = env.types[ctid].size ? env.types[ctid].size : 1;
                        } else if (env.types[ctid].kind == TY_ARRAY || env.types[ctid].kind == TY_PTR) {
                            uint32_t bt = env.types[ctid].base;
                            ensure_type_complete(env, cur.ts, bt, cur.dscr, 0);
                            scale = env.types[bt].size ? env.types[bt].size : 1;
                            if (env.types[ctid].kind == TY_ARRAY) ctid = tu_make_ptr(env, bt);
                        }
                        add += (is_sub ? -n : n) * (int64_t)scale;
                    } else break;
                }
                while (inner_parens > 0 && cur.match(TK_RPAREN)) inner_parens--;
                // Handle pointer arithmetic inside outer parens before closing them: `((arr + 1))`
                while (outer_parens > 0) {
                    if (cur.match(TK_RPAREN)) { outer_parens--; continue; }
                    if (cur.kind() == TK_PLUS || cur.kind() == TK_MINUS) {
                        bool is_sub = (cur.kind() == TK_MINUS);
                        cur.pos++;
                        int64_t n = parse_const_expr(cur, env, depth + 1);
                        uint32_t scale = 1;
                        if (had_amp) {
                            ensure_type_complete(env, cur.ts, ctid, cur.dscr, 0);
                            scale = env.types[ctid].size ? env.types[ctid].size : 1;
                        } else if (env.types[ctid].kind == TY_ARRAY || env.types[ctid].kind == TY_PTR) {
                            uint32_t bt = env.types[ctid].base;
                            ensure_type_complete(env, cur.ts, bt, cur.dscr, 0);
                            scale = env.types[bt].size ? env.types[bt].size : 1;
                        }
                        add += (is_sub ? -n : n) * (int64_t)scale;
                        continue;
                    }
                    break;
                }
                if (cur.kind() == TK_PLUS || cur.kind() == TK_MINUS) {
                    bool is_sub = (cur.kind() == TK_MINUS);
                    cur.pos++;
                    int64_t n = parse_const_expr(cur, env, depth + 1);
                    uint32_t scale = 1;
                    if (outer_cast_tid != UINT32_MAX && env.types[outer_cast_tid].kind == TY_PTR) {
                        uint32_t bt = env.types[outer_cast_tid].base;
                        ensure_type_complete(env, cur.ts, bt, cur.dscr, 0);
                        scale = env.types[bt].size ? env.types[bt].size : 1;
                    } else if (had_amp) {
                        ensure_type_complete(env, cur.ts, ctid, cur.dscr, 0);
                        scale = env.types[ctid].size ? env.types[ctid].size : 1;
                    } else if (env.types[ctid].kind == TY_ARRAY || env.types[ctid].kind == TY_PTR) {
                        uint32_t bt = env.types[ctid].base;
                        ensure_type_complete(env, cur.ts, bt, cur.dscr, 0);
                        scale = env.types[bt].size ? env.types[bt].size : 1;
                    }
                    add += (is_sub ? -n : n) * (int64_t)scale;
                }
                res.ival = add;
                return res;
                }
            }
        }
        cur.pos = save;
    }
    // Fast float literal (including cast-wrapped `((float)(-0.00055f))` in FFmpeg aacsbr.c Q31!)
    if (cur.kind() == TK_FLOAT || ((cur.kind() == TK_MINUS || cur.kind() == TK_PLUS) && cur.kind(1) == TK_FLOAT)) {
        uint32_t fsave = cur.pos;
        bool neg = false;
        if (cur.kind() == TK_MINUS) { neg = true; cur.pos++; }
        else if (cur.kind() == TK_PLUS) { cur.pos++; }
        uint64_t bits = cur.tok_val();
        cur.pos++;
        int rem_p = outer_parens;
        while (rem_p > 0 && cur.match(TK_RPAREN)) rem_p--;
        uint8_t ak = cur.kind();
        if (rem_p == 0 && (ak == TK_COMMA || ak == TK_RBRACE || ak == TK_SEMI || ak == TK_EOF)) {
            double dv = 0; memcpy(&dv, &bits, 8);
            if (neg) dv = -dv;
            res.is_float = true;
            res.fval = dv;
            res.ival = (int64_t)dv;
            return res;
        }
        cur.pos = fsave;
    }

    // Not a string or symbol-address reloc -> rewind outer parens/casts so expression evaluator sees full expression!
    cur.pos = outer_save;

    // Single float literal (only when immediately terminated, NOT an expression like `1024.0 - 1.0 / 32768.0`!)
    if (cur.kind() == TK_FLOAT || ((cur.kind() == TK_MINUS || cur.kind() == TK_PLUS) && cur.kind(1) == TK_FLOAT)) {
        uint32_t fsave = cur.pos;
        bool neg = false;
        if (cur.kind() == TK_MINUS) { neg = true; cur.pos++; }
        else if (cur.kind() == TK_PLUS) { cur.pos++; }
        uint64_t bits = cur.tok_val();
        cur.pos++;
        uint8_t ak = cur.kind();
        if (ak == TK_COMMA || ak == TK_RBRACE || ak == TK_SEMI || ak == TK_EOF) {
            double dv = 0; memcpy(&dv, &bits, 8);
            if (neg) dv = -dv;
            res.is_float = true;
            res.fval = dv;
            res.ival = (int64_t)dv;
            return res;
        }
        cur.pos = fsave;
    }

    if (expr_has_float_tok(cur, &env)) {
        ConstFloatEval fev{cur, env, depth + 1, ltabs};
        ConstFloatVal fv = fev.eval_cond();
        if (fev.failed && env.diags) {
            tu_emit_diag(env, DIAG_ERROR, DSTG_DECL, cur.offs[outer_save], cur.lens[outer_save],
                         "initializer element is not a compile-time constant");
            // Advance past any unconsumed expression tokens up to top-level ',' / ';' / '}'
            int pd = 0, bd = 0, br = 0;
            while (cur.pos < cur.end) {
                uint8_t ek = cur.kind();
                if (pd == 0 && bd == 0 && br == 0 && (ek == TK_COMMA || ek == TK_SEMI || ek == TK_RBRACE || ek == TK_EOF)) break;
                if (ek == TK_LPAREN) pd++; else if (ek == TK_RPAREN) { if (pd > 0) pd--; }
                else if (ek == TK_LBRACK) br++; else if (ek == TK_RBRACK) { if (br > 0) br--; }
                else if (ek == TK_LBRACE) bd++; else if (ek == TK_RBRACE) { if (bd > 0) bd--; else break; }
                cur.pos++;
            }
        }
        res.is_float = fv.is_float;
        res.fval     = fv.fval;
        res.ival     = fv.ival;
        return res;
    }

    ConstEval cev{cur, env, depth + 1, ltabs};
    res.ival = cev.eval_cond();
    if (cev.failed) {
        // Check if this is a constant-condition ternary yielding an address constant (e.g. `COND ? &sym : 0` or `(0 ? 0 : (ulong)&"STR")`)!
        uint32_t expr_end = outer_save;
        {
            int pd = 0, bd = 0, br = 0;
            uint32_t p = outer_save;
            while (p < cur.end) {
                uint8_t ek = __ldg(cur.kinds + p);
                if (pd == 0 && bd == 0 && br == 0 && (ek == TK_COMMA || ek == TK_SEMI || ek == TK_RBRACE || ek == TK_EOF)) break;
                if (ek == TK_LPAREN) pd++; else if (ek == TK_RPAREN) { if (pd > 0) pd--; }
                else if (ek == TK_LBRACK) br++; else if (ek == TK_RBRACK) { if (br > 0) br--; }
                else if (ek == TK_LBRACE) bd++; else if (ek == TK_RBRACE) { if (bd > 0) bd--; else break; }
                p++;
            }
            expr_end = p;
        }
        uint32_t scan_s = outer_save, scan_e = expr_end;
        while (scan_s + 1u < scan_e && __ldg(cur.kinds + scan_s) == TK_LPAREN && __ldg(cur.kinds + scan_e - 1u) == TK_RPAREN) {
            int pd = 0; bool wraps = true;
            for (uint32_t p = scan_s; p + 1u < scan_e; p++) {
                uint8_t ek = __ldg(cur.kinds + p);
                if (ek == TK_LPAREN) pd++;
                else if (ek == TK_RPAREN) { pd--; if (pd == 0) { wraps = false; break; } }
            }
            if (!wraps) break;
            scan_s++; scan_e--;
        }
        uint32_t qpos = UINT32_MAX, cpos = UINT32_MAX;
        {
            int pd = 0, bd = 0, br = 0, qd = 0;
            for (uint32_t p = scan_s; p < scan_e; p++) {
                uint8_t ek = __ldg(cur.kinds + p);
                if (ek == TK_LPAREN) pd++; else if (ek == TK_RPAREN) { if (pd > 0) pd--; }
                else if (ek == TK_LBRACK) br++; else if (ek == TK_RBRACK) { if (br > 0) br--; }
                else if (ek == TK_LBRACE) bd++; else if (ek == TK_RBRACE) { if (bd > 0) bd--; else break; }
                else if (pd == 0 && bd == 0 && br == 0) {
                    if (ek == TK_QUEST) { if (qd == 0 && qpos == UINT32_MAX) qpos = p; qd++; }
                    else if (ek == TK_COLON && qd > 0) { qd--; if (qd == 0 && cpos == UINT32_MAX) cpos = p; }
                }
            }
        }
        if (qpos != UINT32_MAX && cpos != UINT32_MAX && qpos > scan_s) {
            TokCursor cond_c{cur.ts, scan_s, qpos, cur.dscr};
            ConstEval cond_ev{cond_c, env, depth + 1, ltabs};
            int64_t cv = cond_ev.eval_cond();
            if (!cond_ev.failed && cond_c.pos == qpos) {
                uint32_t bs = cv ? (qpos + 1u) : (cpos + 1u);
                uint32_t be = cv ? cpos : scan_e;
                if (bs < be) {
                    TokCursor bc{cur.ts, bs, be, cur.dscr};
                    GlobalInitVal br_res = eval_global_scalar_init(bc, env, depth + 1, ltabs);
                    cur.pos = expr_end;
                    return br_res;
                }
            }
        }
        if (env.diags) {
            tu_emit_diag(env, DIAG_ERROR, DSTG_DECL, cur.offs[outer_save], cur.lens[outer_save],
                         "initializer element is not a compile-time constant");
        }
        cur.pos = expr_end;
    }
    return res;
}

__device__ inline void write_data_bitfield(TuEnv& env, uint32_t base_off, uint8_t bo, uint8_t bw, uint64_t val, bool to_rodata = false) {
    if (bw == 0) return;
    uint8_t* dst_buf = to_rodata ? env.rodata : env.data;
    uint32_t dst_cap = to_rodata ? env.rodata_cap : env.data_cap;
    uint32_t byte_off = base_off + (uint32_t)(bo / 8u);
    uint32_t bit_in   = (uint32_t)(bo % 8u);
    uint32_t rem      = bw;
    uint64_t v        = val;
    while (rem > 0u && byte_off < dst_cap) {
        uint32_t take = 8u - bit_in;
        if (take > rem) take = rem;
        uint8_t take_mask = (take >= 8u) ? 0xFFu : (uint8_t)((1u << take) - 1u);
        uint8_t mask = (uint8_t)(take_mask << bit_in);
        uint8_t bits = (uint8_t)(((uint8_t)(v & take_mask)) << bit_in);
        dst_buf[byte_off] = (uint8_t)((dst_buf[byte_off] & (uint8_t)~mask) | bits);
        v >>= take;
        rem -= take;
        bit_in = 0u;
        byte_off++;
    }
}

__device__ inline void write_data_scalar(TuEnv& env, uint32_t data_off, uint32_t tid, const GlobalInitVal& v, uint8_t target_sec = SEC_DATA, bool dedup_reloc = false, bool to_rodata = false, uint32_t diag_off = 0u, uint32_t diag_len = 0u) {
    const TypeRec& t = env.types[tid];
    uint8_t* dst_buf = to_rodata ? env.rodata : env.data;
    uint32_t dst_cap = to_rodata ? env.rodata_cap : env.data_cap;
    uint8_t* dst = dst_buf + data_off;
    if (data_off + t.size > dst_cap) return;

    if (v.has_reloc && (t.size == 8 || t.size == 4)) {
        if (to_rodata) {
            if (env.diags) {
                tu_emit_diag(env, DIAG_ERROR, DSTG_DECL, diag_off, diag_len,
                             "constexpr initializer element is not constant");
            }
            for (uint32_t i = 0; i < t.size; i++) dst[i] = 0;
            return;
        }
        uint8_t rtype = (t.size == 8) ? R_X86_64_64 : R_X86_64_32S;
        RelocRec rec = {data_off, v.reloc_target, (int32_t)v.ival, rtype, v.reloc_tkind, target_sec, 0};
        if (dedup_reloc && env.single_threaded) {
            uint32_t n = env.num_data_relocs;
            uint32_t lo = (n > 256u) ? (n - 256u) : 0u;
            for (uint32_t k = n; k > lo; k--) {
                if (env.data_relocs[k - 1u].offset == data_off && env.data_relocs[k - 1u].src_sec == target_sec) {
                    env.data_relocs[k - 1u] = rec;
                    for (uint32_t i = 0; i < t.size; i++) dst[i] = 0;
                    return;
                }
            }
        }
        uint32_t ridx = env.single_threaded ? (env.num_data_relocs++) : atomicAdd(&env.num_data_relocs, 1u);
        if (ridx < env.max_data_relocs) env.data_relocs[ridx] = rec;
        for (uint32_t i = 0; i < t.size; i++) dst[i] = 0;
        return;
    }
    if (!to_rodata && dedup_reloc && env.single_threaded && (t.size == 8 || t.size == 4)) {
        uint32_t n = env.num_data_relocs;
        uint32_t lo = (n > 256u) ? (n - 256u) : 0u;
        for (uint32_t k = n; k > lo; k--) {
            if (env.data_relocs[k - 1u].offset == data_off && env.data_relocs[k - 1u].src_sec == target_sec) {
                env.data_relocs[k - 1u] = env.data_relocs[--env.num_data_relocs];
                break;
            }
        }
    }
    if (t.kind == TY_F32) {
        float fv = v.is_float ? (float)v.fval : (float)v.ival;
        uint32_t bits; memcpy(&bits, &fv, 4);
        memcpy(dst, &bits, 4);
    } else if (t.kind == TY_F64 || t.kind == TY_F80) {
        double dv = v.is_float ? v.fval : (double)v.ival;
        uint64_t bits; memcpy(&bits, &dv, 8);
        memcpy(dst, &bits, 8);
    } else {
        uint64_t u = (uint64_t)v.ival;
        if (t.kind == TY_BOOL) u = (u != 0) ? 1 : 0;
        for (uint32_t i = 0; i < t.size && i < 8; i++) dst[i] = (uint8_t)((u >> (i * 8)) & 0xFF);
    }
}

__device__ inline bool match_compound_lit_prefix(
    const TokCursor& cur, TuEnv& env, int depth, const LocalTypedefTable* ltabs,
    uint32_t& out_lb_pos, int& out_np, uint32_t& out_after_pos)
{
    if (cur.kind() != TK_LPAREN) return false;
    TokCursor probe{cur.ts, cur.pos, cur.end, cur.dscr};
    int np = 0;
    while (probe.kind() == TK_LPAREN) {
        TokCursor tp{probe.ts, probe.pos + 1, probe.end, probe.dscr};
        if (is_type_start(tp, env, ltabs)) {
            probe.pos++;
            parse_type_name(probe, env, depth + 1, ltabs);
            if (probe.match(TK_RPAREN) && probe.kind() == TK_LBRACE) {
                uint32_t lb_pos = probe.pos;
                probe.skip_balanced(TK_LBRACE, TK_RBRACE);
                bool ok_p = true;
                for (int pk = 0; pk < np; pk++) {
                    if (!probe.match(TK_RPAREN)) { ok_p = false; break; }
                }
                uint8_t ak = probe.kind();
                if (ok_p && (ak == TK_COMMA || ak == TK_RBRACE || ak == TK_SEMI || ak == TK_EOF)) {
                    out_lb_pos = lb_pos;
                    out_np = np;
                    out_after_pos = probe.pos;
                    return true;
                }
            }
            return false;
        }
        probe.pos++;
        np++;
    }
    return false;
}

static __device__ __noinline__ void emit_global_init_ex(
    TokCursor& cur, TuEnv& env, uint32_t data_off, uint32_t tid, int depth,
    uint8_t target_sec, const LocalTypedefTable* ltabs, bool dedup_reloc, bool to_rodata = false)
{
    if (depth > 16) return;
    ensure_type_complete(env, cur.ts, tid, cur.dscr, 0);
    uint8_t* dst_buf = to_rodata ? env.rodata : env.data;
    uint32_t dst_cap = to_rodata ? env.rodata_cap : env.data_cap;
    // Strip C99 compound literal prefix `(raw_spinlock_t){...}` AND parenthesized `((kernel_cap_t){...})`!
    const TypeRec& t = env.types[tid];
    int clit_parens = 0;
    if (cur.kind() == TK_LPAREN && (ty_is_agg(t) || t.kind == TY_ARRAY)) {
        uint32_t lb_pos = 0, after_pos = 0;
        int np = 0;
        if (match_compound_lit_prefix(cur, env, depth, ltabs, lb_pos, np, after_pos)) {
            cur.pos = lb_pos;
            clit_parens = np;
        }
    }

    // String literal initializing char[] / char8_t[] / char16_t[] / char32_t[] / wchar_t[] (including flexible array members!)
    if (t.kind == TY_ARRAY && cur.kind() == TK_STR) {
        const TypeRec& et = env.types[t.base];
        StrLitKind slk = tok_str_seq_kind(cur);
        if ((et.kind == TY_I8 || et.kind == TY_U8) && (slk == SLK_NARROW || slk == SLK_UTF8)) {
            uint32_t w = 0;
            uint32_t max_w = t.is_complete ? t.size : UINT32_MAX;
            while (cur.kind() == TK_STR) {
                const char* s = cur.tok_str();
                uint32_t l = cur.tok_len();
                uint32_t i = str_lit_prefix_len(s, l, cur.tok_flags());
                uint32_t end = (l > 0) ? (l - 1) : 0;
                while (i < end) {
                    if (s[i] == '\\') {
                        i++;
                        if (i < end && (s[i] == 'u' || s[i] == 'U')) {
                            uint32_t cp = (uint32_t)decode_escape_char(s, i, end);
                            emit_utf8_cp(cp, dst_buf, w, max_w, data_off, dst_cap);
                        } else {
                            int ch = decode_escape_char(s, i, end);
                            if (w < max_w && data_off + w < dst_cap) dst_buf[data_off + w] = (uint8_t)ch;
                            w++;
                        }
                    } else {
                        if (w < max_w && data_off + w < dst_cap) dst_buf[data_off + w] = (uint8_t)s[i];
                        i++; w++;
                    }
                }
                cur.pos++;
            }
            return;
        }
        if ((et.kind == TY_U16 || et.kind == TY_I16) && slk == SLK_CHAR16) {
            uint32_t w = 0;
            while (cur.kind() == TK_STR) {
                const char* s = cur.tok_str();
                uint32_t l = cur.tok_len();
                uint32_t i = str_lit_prefix_len(s, l, cur.tok_flags());
                uint32_t end = (l > 0) ? (l - 1) : 0;
                while (i < end) {
                    uint32_t cp = (uint32_t)decode_utf8_or_escape(s, i, end, true);
                    if (cp > 0xFFFFu && cp <= 0x10FFFFu) {
                        uint32_t v = cp - 0x10000u;
                        uint16_t hi = (uint16_t)(0xD800u | (v >> 10));
                        uint16_t lo = (uint16_t)(0xDC00u | (v & 0x3FFu));
                        if ((!t.is_complete || w * 2u + 2u <= t.size) && data_off + w * 2u + 2u <= dst_cap)
                            memcpy(dst_buf + data_off + w * 2u, &hi, 2u);
                        w++;
                        if ((!t.is_complete || w * 2u + 2u <= t.size) && data_off + w * 2u + 2u <= dst_cap)
                            memcpy(dst_buf + data_off + w * 2u, &lo, 2u);
                        w++;
                    } else {
                        uint16_t u16 = (uint16_t)cp;
                        if ((!t.is_complete || w * 2u + 2u <= t.size) && data_off + w * 2u + 2u <= dst_cap)
                            memcpy(dst_buf + data_off + w * 2u, &u16, 2u);
                        w++;
                    }
                }
                cur.pos++;
            }
            return;
        }
        if ((et.kind == TY_I32 || et.kind == TY_U32) && (slk == SLK_WIDE || slk == SLK_CHAR32)) {
            uint32_t w = 0;
            while (cur.kind() == TK_STR) {
                const char* s = cur.tok_str();
                uint32_t l = cur.tok_len();
                uint32_t i = str_lit_prefix_len(s, l, cur.tok_flags());
                uint32_t end = (l > 0) ? (l - 1) : 0;
                while (i < end) {
                    int32_t cp = decode_utf8_or_escape(s, i, end, true);
                    if ((!t.is_complete || w * 4u + 4u <= t.size) && data_off + w * 4u + 4u <= dst_cap) {
                        memcpy(dst_buf + data_off + w * 4u, &cp, 4u);
                    }
                    w++;
                }
                cur.pos++;
            }
            return;
        }
    }

    auto try_fast_int = [&](uint32_t off, uint32_t etid) -> bool {
        const TypeRec& et = env.types[etid];
        if (!ty_is_int(et) || et.size == 0 || et.size > 8) return false;
        uint8_t k0 = cur.kind();
        if (k0 == TK_INT) {
            uint8_t k1 = cur.kind(1);
            if (k1 == TK_COMMA || k1 == TK_RBRACE) {
                uint64_t u = cur.tok_val();
                if (et.kind == TY_BOOL) u = (u != 0) ? 1 : 0;
                if (off + et.size <= dst_cap) {
                    uint8_t* dst = dst_buf + off;
                    for (uint32_t b = 0; b < et.size; b++) dst[b] = (uint8_t)((u >> (b * 8)) & 0xFF);
                }
                cur.pos++;
                return true;
            }
        } else if (k0 == TK_MINUS && cur.kind(1) == TK_INT) {
            uint8_t k2 = cur.kind(2);
            if (k2 == TK_COMMA || k2 == TK_RBRACE) {
                uint64_t u = (uint64_t)(-(int64_t)cur.tok_val(1));
                if (et.kind == TY_BOOL) u = (u != 0) ? 1 : 0;
                if (off + et.size <= dst_cap) {
                    uint8_t* dst = dst_buf + off;
                    for (uint32_t b = 0; b < et.size; b++) dst[b] = (uint8_t)((u >> (b * 8)) & 0xFF);
                }
                cur.pos += 2;
                return true;
            }
        }
        return false;
    };

    if (cur.kind() == TK_LBRACE) {
        uint32_t lbrace_pos = cur.pos;
        uint32_t rbrace_end = (cur.ts->d_match && cur.ts->d_match[lbrace_pos] != UINT32_MAX && cur.ts->d_match[lbrace_pos] < cur.end)
                              ? (cur.ts->d_match[lbrace_pos] + 1) : UINT32_MAX;
        cur.pos++;
        // C23 empty `{}` zero-initializer (valid in C23 for scalars, structs, unions, arrays; pedantic error in C99/C11/C17)
        if (cur.kind() == TK_RBRACE) {
            if (!cf_is_c23(env.compile_flags) && tu_is_pedantic_err(env) && env.diags) {
                tu_emit_diag(env, DIAG_ERROR, DSTG_DECL, cur.offs[lbrace_pos], cur.lens[lbrace_pos],
                             "ISO C forbids empty initializer braces");
            }
            if (t.is_complete && t.size > 0u && data_off + t.size <= dst_cap) {
                for (uint32_t z = 0u; z < t.size; z++) dst_buf[data_off + z] = 0u;
            }
            cur.pos++;
            while (clit_parens > 0 && cur.match(TK_RPAREN)) clit_parens--;
            return;
        }
        if (t.kind == TY_ARRAY) {
            const TypeRec& et = env.types[t.base];
            // Braced string literal initializing char[] / char16_t[] / char32_t[] / wchar_t[]: `{ "abc" }` / `{ u"abc" }` / `{ U"abc" }` / `{ L"abc" }`
            if (cur.kind() == TK_STR) {
                StrLitKind slk = tok_str_seq_kind(cur);
                bool match_str = ((et.kind == TY_I8 || et.kind == TY_U8) && (slk == SLK_NARROW || slk == SLK_UTF8)) ||
                                 ((et.kind == TY_U16 || et.kind == TY_I16) && slk == SLK_CHAR16) ||
                                 ((et.kind == TY_I32 || et.kind == TY_U32) && (slk == SLK_WIDE || slk == SLK_CHAR32));
                if (match_str) {
                    emit_global_init_ex(cur, env, data_off, tid, depth + 1, target_sec, ltabs, dedup_reloc, to_rodata);
                    if (rbrace_end != UINT32_MAX) cur.pos = rbrace_end;
                    else cur.match(TK_RBRACE);
                    while (clit_parens > 0 && cur.match(TK_RPAREN)) clit_parens--;
                    return;
                }
            }
            uint32_t esz = et.size;
            bool elem_is_int = ty_is_int(et) && esz > 0 && esz <= 8;
            bool elem_is_flat_struct = (et.kind == TY_STRUCT && et.members_count > 0 && et.members_count <= 8);
            if (elem_is_flat_struct) {
                for (uint32_t k = 0; k < et.members_count; k++) {
                    const FieldRec& f = env.fields[et.members_start + k];
                    if (f.is_anon || f.name_len == 0 || f.bit_width > 0 || !ty_is_int(env.types[f.type_id])) {
                        elem_is_flat_struct = false; break;
                    }
                }
            }
            uint32_t idx = 0;
            bool any_desig = dedup_reloc;
            // Tight register-only inner loop for flat integer literal arrays (metasound_data.h, dcadata.c, vvc/data.c!)
            if (elem_is_int && (esz == 1 || esz == 2 || esz == 4 || esz == 8)) {
                const uint8_t*  kinds = cur.kinds;
                const uint64_t* vals  = cur.vals;
                uint32_t p = cur.pos, end_p = cur.end;
                uint32_t alen = t.is_complete ? t.array_len : UINT32_MAX;
                bool is_bool = (et.kind == TY_BOOL);
                uint8_t* dbase = dst_buf;
                uint32_t dcap  = dst_cap;
                while (p < end_p) {
                    uint8_t k0 = __ldg(kinds + p);
                    if (k0 == TK_RBRACE) break;
                    uint64_t u;
                    uint32_t np;
                    if (k0 == TK_INT) {
                        uint8_t k1 = (p + 1 < end_p) ? __ldg(kinds + p + 1) : TK_EOF;
                        if (k1 != TK_COMMA && k1 != TK_RBRACE) break;
                        u = __ldg(vals + p);
                        np = (k1 == TK_COMMA) ? (p + 2) : (p + 1);
                    } else if (k0 == TK_MINUS && p + 1 < end_p && __ldg(kinds + p + 1) == TK_INT) {
                        uint8_t k2 = (p + 2 < end_p) ? __ldg(kinds + p + 2) : TK_EOF;
                        if (k2 != TK_COMMA && k2 != TK_RBRACE) break;
                        u = (uint64_t)(-(int64_t)__ldg(vals + p + 1));
                        np = (k2 == TK_COMMA) ? (p + 3) : (p + 2);
                    } else {
                        break;
                    }
                    if (idx < alen) {
                        uint32_t eoff = data_off + idx * esz;
                        if (is_bool) u = (u != 0) ? 1 : 0;
                        if (eoff + esz <= dcap) {
                            if (esz == 1)      dbase[eoff] = (uint8_t)u;
                            else if (esz == 2) { dbase[eoff] = (uint8_t)u; dbase[eoff + 1] = (uint8_t)(u >> 8); }
                            else if (esz == 4) { uint32_t v32 = (uint32_t)u; memcpy(dbase + eoff, &v32, 4); }
                            else               { memcpy(dbase + eoff, &u, 8); }
                        }
                    }
                    idx++;
                    p = np;
                }
                cur.pos = p;
            } else if ((et.kind == TY_F32 || et.kind == TY_F64 || et.kind == TY_F80) && (esz == 4 || esz == 8 || esz == 16)) {
                // Tight register-only inner loop for flat float/double literal arrays (on2avcdata.c!)
                const uint8_t*  kinds = cur.kinds;
                const uint64_t* vals  = cur.vals;
                uint32_t p = cur.pos, end_p = cur.end;
                uint32_t alen = t.is_complete ? t.array_len : UINT32_MAX;
                uint8_t* dbase = dst_buf;
                uint32_t dcap  = dst_cap;
                bool is_f32 = (et.kind == TY_F32);
                while (p < end_p) {
                    uint8_t k0 = __ldg(kinds + p);
                    if (k0 == TK_RBRACE) break;
                    bool neg = false;
                    uint32_t vp = p;
                    if (k0 == TK_MINUS || k0 == TK_PLUS) {
                        neg = (k0 == TK_MINUS);
                        vp = p + 1;
                        if (vp >= end_p) break;
                        k0 = __ldg(kinds + vp);
                    }
                    if (k0 != TK_FLOAT && k0 != TK_INT) break;
                    uint8_t k1 = (vp + 1 < end_p) ? __ldg(kinds + vp + 1) : TK_EOF;
                    if (k1 != TK_COMMA && k1 != TK_RBRACE) break;
                    uint64_t raw = __ldg(vals + vp);
                    double dv;
                    if (k0 == TK_FLOAT) memcpy(&dv, &raw, 8);
                    else dv = (double)(int64_t)raw;
                    if (neg) dv = -dv;
                    if (idx < alen) {
                        uint32_t eoff = data_off + idx * esz;
                        if (eoff + esz <= dcap) {
                            if (is_f32) {
                                float fv = (float)dv;
                                uint32_t b32; memcpy(&b32, &fv, 4);
                                memcpy(dbase + eoff, &b32, 4);
                            } else {
                                uint64_t b64; memcpy(&b64, &dv, 8);
                                memcpy(dbase + eoff, &b64, 8);
                            }
                        }
                    }
                    idx++;
                    p = (k1 == TK_COMMA) ? (vp + 2) : (vp + 1);
                }
                cur.pos = p;
            }
            while (cur.pos < cur.end && cur.kind() != TK_RBRACE) {
                uint32_t range_hi = UINT32_MAX;
                if (cur.kind() == TK_LBRACK) {
                    any_desig = true;
                    cur.pos++;
                    idx = (uint32_t)parse_const_expr(cur, env, depth + 1);
                    if (cur.match(TK_ELLIPSIS)) {
                        range_hi = (uint32_t)parse_const_expr(cur, env, depth + 1);
                    }
                    cur.match(TK_RBRACK);
                    // Handle chained designator `[i].field = val`
                    if (cur.kind() == TK_DOT || cur.kind() == TK_LBRACK) {
                        uint32_t cur_off = data_off + idx * esz;
                        uint32_t cur_tid = t.base;
                        while (cur.kind() == TK_DOT || cur.kind() == TK_LBRACK) {
                            if (cur.match(TK_DOT) && cur.kind() == TK_IDENT) {
                                FieldRec f{}; uint32_t ex = 0;
                                if (tu_find_field(env, cur.ts->d_src, cur_tid, cur.tok_val(), cur.tok_str(), cur.tok_len(), f, ex)) {
                                    cur_off += f.offset + ex; cur_tid = f.type_id;
                                }
                                cur.pos++;
                            } else if (cur.match(TK_LBRACK)) {
                                uint32_t si = (uint32_t)parse_const_expr(cur, env, depth + 1);
                                cur.match(TK_RBRACK);
                                if (env.types[cur_tid].kind == TY_ARRAY) {
                                    cur_tid = env.types[cur_tid].base;
                                    cur_off += si * env.types[cur_tid].size;
                                }
                            } else break;
                        }
                        cur.match(TK_ASSIGN);
                        emit_global_init_ex(cur, env, cur_off, cur_tid, depth + 1, target_sec, ltabs, true, to_rodata);
                        idx++;
                        if (!cur.match(TK_COMMA)) break;
                        continue;
                    }
                    cur.match(TK_ASSIGN);
                }
                if (range_hi != UINT32_MAX && range_hi >= idx) {
                    // GNU range designator `[lo ... hi] = val`
                    uint32_t save_v = cur.pos;
                    uint32_t lim = (range_hi < t.array_len) ? range_hi : (t.array_len ? t.array_len - 1 : 0);
                    uint32_t after_v = save_v;
                    for (uint32_t ri = idx; ri <= lim && ri < idx + 4096u; ri++) {
                        cur.pos = save_v;
                        emit_global_init_ex(cur, env, data_off + ri * esz, t.base, depth + 1, target_sec, ltabs, true, to_rodata);
                        after_v = cur.pos;
                    }
                    if (after_v == save_v) {
                        if (cur.kind() == TK_LBRACE) cur.skip_balanced(TK_LBRACE, TK_RBRACE);
                        else eval_global_scalar_init(cur, env, depth + 1, ltabs);
                    } else cur.pos = after_v;
                    idx = range_hi + 1;
                    if (!cur.match(TK_COMMA)) break;
                    continue;
                }
                if (idx < t.array_len || !t.is_complete) {
                    uint32_t eoff = data_off + idx * esz;
                    if (elem_is_int && try_fast_int(eoff, t.base)) {
                        // Zero-recursion fast path for integer tables (dcadata.c, on2avcdata.c, aactab.c)!
                    } else if (elem_is_flat_struct && cur.kind() == TK_LBRACE && cur.kind(1) != TK_DOT) {
                        // Zero-recursion fast path for flat integer struct tables (hqxvlc.c 30K {a,b,c} elements!)
                        uint32_t save_p = cur.pos;
                        cur.pos++;
                        bool fast_ok = true;
                        uint32_t fk = 0;
                        while (cur.pos < cur.end && cur.kind() != TK_RBRACE) {
                            if (fk < et.members_count) {
                                const FieldRec& f = env.fields[et.members_start + fk];
                                if (!try_fast_int(eoff + f.offset, f.type_id)) { fast_ok = false; break; }
                                fk++;
                            } else { fast_ok = false; break; }
                            if (!cur.match(TK_COMMA)) break;
                        }
                        if (fast_ok && cur.match(TK_RBRACE)) {
                            // Done with zero recursion!
                        } else {
                            cur.pos = save_p;
                            emit_global_init_ex(cur, env, eoff, t.base, depth + 1, target_sec, ltabs, any_desig, to_rodata);
                        }
                    } else {
                        emit_global_init_ex(cur, env, eoff, t.base, depth + 1, target_sec, ltabs, any_desig, to_rodata);
                    }
                } else {
                    // skip extra initializer element
                    if (cur.kind() == TK_LBRACE) cur.skip_balanced(TK_LBRACE, TK_RBRACE);
                    else eval_global_scalar_init(cur, env, depth + 1, ltabs);
                }
                idx++;
                if (!cur.match(TK_COMMA)) break;
            }
        } else if (t.kind == TY_STRUCT || t.kind == TY_UNION) {
            uint32_t fidx = 0;
            bool any_desig = dedup_reloc;
            while (cur.pos < cur.end && cur.kind() != TK_RBRACE) {
                bool had_dot = false;
                bool is_gnu_colon = (cur.kind() == TK_IDENT && cur.kind(1) == TK_COLON);
                if (cur.kind() == TK_DOT || is_gnu_colon) {
                    had_dot = true;
                    any_desig = true;
                    if (!is_gnu_colon) cur.pos++;
                    FieldRec f{}; uint32_t ex = 0;
                    bool found_f = false;
                    bool direct_found = false;
                    if (cur.kind() == TK_IDENT) {
                        for (uint32_t k = 0; k < t.members_count; k++) {
                            const FieldRec& cf = env.fields[t.members_start + k];
                            if (!cf.is_anon && cf.name_hash == cur.tok_val() && cf.name_len == cur.tok_len() &&
                                dev_streq(tu_str_ptr(env, cur.ts->d_src, cf.name_off), cf.name_len, cur.tok_str(), cur.tok_len())) {
                                fidx = k; f = cf; ex = 0; found_f = true; direct_found = true; break;
                            }
                        }
                        if (!found_f) {
                            found_f = tu_find_field(env, cur.ts->d_src, tid, cur.tok_val(), cur.tok_str(), cur.tok_len(), f, ex);
                        }
                        cur.pos++;
                    }
                    // Handle chained designators `.a.b[i].c = val` OR ANY anonymous inner struct/union field (even at offset 0!)
                    if (cur.kind() == TK_DOT || cur.kind() == TK_LBRACK || (found_f && !direct_found)) {
                        uint32_t cur_off = data_off + (found_f ? (f.offset + ex) : 0);
                        uint32_t cur_tid = found_f ? f.type_id : TID_I32;
                        uint8_t bw = found_f ? f.bit_width : 0;
                        uint8_t bo = found_f ? f.bit_offset : 0;
                        while (cur.kind() == TK_DOT || cur.kind() == TK_LBRACK) {
                            if (cur.match(TK_DOT) && cur.kind() == TK_IDENT) {
                                FieldRec sf{}; uint32_t sex = 0;
                                if (tu_find_field(env, cur.ts->d_src, cur_tid, cur.tok_val(), cur.tok_str(), cur.tok_len(), sf, sex)) {
                                    cur_off += sf.offset + sex; cur_tid = sf.type_id; bw = sf.bit_width; bo = sf.bit_offset;
                                }
                                cur.pos++;
                            } else if (cur.match(TK_LBRACK)) {
                                uint32_t si = (uint32_t)parse_const_expr(cur, env, depth + 1);
                                cur.match(TK_RBRACK);
                                if (env.types[cur_tid].kind == TY_ARRAY) {
                                    cur_tid = env.types[cur_tid].base;
                                    cur_off += si * env.types[cur_tid].size;
                                    bw = 0; bo = 0;
                                }
                            } else break;
                        }
                        if (is_gnu_colon) cur.match(TK_COLON);
                        else cur.match(TK_ASSIGN);
                        if (bw > 0) {
                            GlobalInitVal v = eval_global_scalar_init(cur, env, depth + 1, ltabs);
                            write_data_bitfield(env, cur_off, bo, bw, (uint64_t)v.ival, to_rodata);
                        } else {
                            emit_global_init_ex(cur, env, cur_off, cur_tid, depth + 1, target_sec, ltabs, true, to_rodata);
                        }
                        if (!cur.match(TK_COMMA)) break;
                        continue;
                    }
                    if (is_gnu_colon) cur.match(TK_COLON);
                    else cur.match(TK_ASSIGN);
                } else {
                    while (fidx < t.members_count && field_is_unnamed_bitfield(env, env.fields[t.members_start + fidx])) {
                        fidx++;
                    }
                }
                if (fidx < t.members_count) {
                    const FieldRec& f = env.fields[t.members_start + fidx];
                    const TypeRec& ft = env.types[f.type_id];
                    // Empty struct field: only consumes `{}` or `(empty_s){}` when braced; skipped when unbraced!
                    if (!had_dot && ft.kind == TY_STRUCT && ft.members_count == 0 && cur.kind() != TK_LBRACE) {
                        uint32_t lb_p = 0, af_p = 0; int np_p = 0;
                        if (!match_compound_lit_prefix(cur, env, depth, ltabs, lb_p, np_p, af_p)) {
                            fidx++;
                            continue;
                        }
                    }
                    if (f.bit_width > 0) {
                        GlobalInitVal v = eval_global_scalar_init(cur, env, depth + 1, ltabs);
                        write_data_bitfield(env, data_off + f.offset, f.bit_offset, f.bit_width, (uint64_t)v.ival, to_rodata);
                    } else if (!try_fast_int(data_off + f.offset, f.type_id)) {
                        emit_global_init_ex(cur, env, data_off + f.offset, f.type_id, depth + 1, target_sec, ltabs, any_desig, to_rodata);
                    }
                    fidx = (t.kind == TY_UNION) ? t.members_count : (fidx + 1);
                } else {
                    if (cur.kind() == TK_LBRACE) cur.skip_balanced(TK_LBRACE, TK_RBRACE);
                    else eval_global_scalar_init(cur, env, depth + 1, ltabs);
                }
                if (!cur.match(TK_COMMA)) break;
            }
        } else {
            // Scalar wrapped in { val }
            if (cur.kind() != TK_RBRACE) {
                uint32_t sv_off = cur.tok_off(), sv_len = cur.tok_len();
                if (!try_fast_int(data_off, tid)) {
                    GlobalInitVal v = eval_global_scalar_init(cur, env, depth + 1, ltabs);
                    write_data_scalar(env, data_off, tid, v, target_sec, dedup_reloc, to_rodata, sv_off, sv_len);
                }
                if (cur.match(TK_COMMA) && cur.kind() != TK_RBRACE && env.diags) {
                    tu_emit_diag(env, DIAG_ERROR, DSTG_DECL, cur.tok_off(), cur.tok_len(),
                                 "excess elements in scalar initializer");
                }
            }
        }
        if (rbrace_end != UINT32_MAX) cur.pos = rbrace_end;
        else cur.match(TK_RBRACE);
        while (clit_parens > 0 && cur.match(TK_RPAREN)) clit_parens--;
        return;
    }

    if (ty_is_scalar(t)) {
        uint32_t sv_off = cur.tok_off(), sv_len = cur.tok_len();
        GlobalInitVal v = eval_global_scalar_init(cur, env, depth + 1, ltabs);
        write_data_scalar(env, data_off, tid, v, target_sec, dedup_reloc, to_rodata, sv_off, sv_len);
        return;
    }

    // ISO C99 §6.7.8 unbraced subobject initialization (brace elision for nested arrays, structs, unions)
    if (t.kind == TY_ARRAY) {
        if (t.is_complete && t.array_len == 0) return;
        uint32_t esz = env.types[t.base].size;
        uint32_t lim = t.is_complete ? t.array_len : UINT32_MAX;
        for (uint32_t i = 0; i < lim; i++) {
            uint8_t k = cur.kind();
            if (cur.pos >= cur.end || k == TK_RBRACE || k == TK_SEMI || k == TK_EOF || k == TK_DOT || k == TK_LBRACK ||
                (k == TK_IDENT && cur.kind(1) == TK_COLON)) break;
            emit_global_init_ex(cur, env, data_off + i * esz, t.base, depth + 1, target_sec, ltabs, dedup_reloc, to_rodata);
            if (i + 1 < lim) {
                if (cur.kind() == TK_COMMA) {
                    uint8_t nk = cur.kind(1);
                    if (nk == TK_RBRACE || nk == TK_DOT || nk == TK_LBRACK || nk == TK_EOF ||
                        (nk == TK_IDENT && cur.kind(2) == TK_COLON)) break;
                    cur.pos++;
                } else {
                    break;
                }
            }
        }
        return;
    }

    if (t.kind == TY_STRUCT || t.kind == TY_UNION) {
        uint32_t fidx = 0;
        bool emitted_any = false;
        while (fidx < t.members_count) {
            while (fidx < t.members_count && field_is_unnamed_bitfield(env, env.fields[t.members_start + fidx])) {
                fidx++;
            }
            if (fidx >= t.members_count) break;
            uint8_t k = cur.kind();
            if (cur.pos >= cur.end || k == TK_RBRACE || k == TK_SEMI || k == TK_EOF || k == TK_DOT || k == TK_LBRACK ||
                (k == TK_IDENT && cur.kind(1) == TK_COLON)) break;
            const FieldRec& f = env.fields[t.members_start + fidx];
            const TypeRec& ft = env.types[f.type_id];
            if (ft.kind == TY_STRUCT && ft.members_count == 0 && k != TK_LBRACE) {
                uint32_t lb_p = 0, af_p = 0; int np_p = 0;
                if (!match_compound_lit_prefix(cur, env, depth, ltabs, lb_p, np_p, af_p)) {
                    fidx++;
                    continue;
                }
            }
            if (emitted_any) {
                if (cur.kind() != TK_COMMA) break;
                uint8_t nk = cur.kind(1);
                if (nk == TK_RBRACE || nk == TK_DOT || nk == TK_LBRACK || nk == TK_EOF ||
                    (nk == TK_IDENT && cur.kind(2) == TK_COLON)) break;
                cur.pos++;
            }
            if (f.bit_width > 0) {
                GlobalInitVal v = eval_global_scalar_init(cur, env, depth + 1, ltabs);
                write_data_bitfield(env, data_off + f.offset, f.bit_offset, f.bit_width, (uint64_t)v.ival, to_rodata);
            } else {
                emit_global_init_ex(cur, env, data_off + f.offset, f.type_id, depth + 1, target_sec, ltabs, dedup_reloc, to_rodata);
            }
            emitted_any = true;
            if (t.kind == TY_UNION) break;
            fidx++;
        }
    }
}

static __device__ __noinline__ void emit_global_init(TokCursor& cur, TuEnv& env, uint32_t data_off, uint32_t tid, int depth, uint8_t target_sec, const LocalTypedefTable* ltabs, bool to_rodata) {
    emit_global_init_ex(cur, env, data_off, tid, depth, target_sec, ltabs, false, to_rodata);
}

__device__ inline void skip_one_scalar_init_tok(TokCursor& cur, uint32_t end_brace) {
    int pdepth = 0;
    while (cur.pos < end_brace) {
        uint8_t k = cur.kind();
        if (k == TK_LBRACE) { cur.skip_balanced(TK_LBRACE, TK_RBRACE); continue; }
        if (k == TK_LPAREN) { pdepth++; cur.pos++; continue; }
        if (k == TK_RPAREN) { if (pdepth > 0) pdepth--; cur.pos++; continue; }
        if (k == TK_COMMA && pdepth == 0) break;
        cur.pos++;
    }
}

static __device__ __noinline__ void skip_init_elem(TokCursor& cur, TuEnv& env, uint32_t tid, uint32_t end_brace, int depth) {
    if (depth > 16 || cur.pos >= end_brace) return;
    if (cur.kind() == TK_LBRACE) {
        cur.skip_balanced(TK_LBRACE, TK_RBRACE);
        return;
    }
    if (cur.kind() == TK_LPAREN) {
        uint32_t lb_p = 0, af_p = 0; int np_p = 0;
        if (match_compound_lit_prefix(cur, env, depth, nullptr, lb_p, np_p, af_p)) {
            cur.pos = (af_p <= end_brace) ? af_p : end_brace;
            return;
        }
    }
    if (tid == UINT32_MAX || tid >= env.max_types) {
        skip_one_scalar_init_tok(cur, end_brace);
        return;
    }
    ensure_type_complete(env, cur.ts, tid, cur.dscr, 0);
    const TypeRec& t = env.types[tid];
    if (ty_is_scalar(t)) {
        skip_one_scalar_init_tok(cur, end_brace);
        return;
    }
    if (t.kind == TY_ARRAY) {
        const TypeRec& et = env.types[t.base];
        if (cur.kind() == TK_STR) {
            StrLitKind slk = tok_str_seq_kind(cur);
            if (((et.kind == TY_I8 || et.kind == TY_U8) && (slk == SLK_NARROW || slk == SLK_UTF8)) ||
                ((et.kind == TY_U16 || et.kind == TY_I16) && slk == SLK_CHAR16) ||
                ((et.kind == TY_I32 || et.kind == TY_U32) && (slk == SLK_WIDE || slk == SLK_CHAR32))) {
                while (cur.pos < end_brace && cur.kind() == TK_STR) cur.pos++;
                return;
            }
        }
        if (!t.is_complete || t.array_len == 0) {
            skip_one_scalar_init_tok(cur, end_brace);
            return;
        }
        for (uint32_t i = 0; i < t.array_len; i++) {
            uint8_t k = cur.kind();
            if (cur.pos >= end_brace || k == TK_DOT || k == TK_LBRACK || (k == TK_IDENT && cur.kind(1) == TK_COLON)) break;
            skip_init_elem(cur, env, t.base, end_brace, depth + 1);
            if (i + 1 < t.array_len) {
                if (cur.pos < end_brace && cur.kind() == TK_COMMA && cur.pos + 1 < end_brace &&
                    cur.kind(1) != TK_DOT && cur.kind(1) != TK_LBRACK &&
                    !(cur.kind(1) == TK_IDENT && cur.kind(2) == TK_COLON)) {
                    cur.pos++;
                } else break;
            }
        }
        return;
    }
    if (t.kind == TY_STRUCT || t.kind == TY_UNION) {
        uint32_t fidx = 0;
        bool any = false;
        while (fidx < t.members_count) {
            while (fidx < t.members_count && field_is_unnamed_bitfield(env, env.fields[t.members_start + fidx])) fidx++;
            if (fidx >= t.members_count) break;
            uint8_t k = cur.kind();
            if (cur.pos >= end_brace || k == TK_DOT || k == TK_LBRACK || (k == TK_IDENT && cur.kind(1) == TK_COLON)) break;
            const FieldRec& f = env.fields[t.members_start + fidx];
            const TypeRec& ft = env.types[f.type_id];
            if (ft.kind == TY_STRUCT && ft.members_count == 0 && k != TK_LBRACE) {
                uint32_t lb_p = 0, af_p = 0; int np_p = 0;
                if (!match_compound_lit_prefix(cur, env, depth, nullptr, lb_p, np_p, af_p)) {
                    fidx++;
                    continue;
                }
            }
            if (any) {
                if (cur.pos >= end_brace || cur.kind() != TK_COMMA || cur.pos + 1 >= end_brace ||
                    cur.kind(1) == TK_DOT || cur.kind(1) == TK_LBRACK ||
                    (cur.kind(1) == TK_IDENT && cur.kind(2) == TK_COLON)) break;
                cur.pos++;
            }
            if (f.bit_width > 0) skip_one_scalar_init_tok(cur, end_brace);
            else skip_init_elem(cur, env, f.type_id, end_brace, depth + 1);
            any = true;
            if (t.kind == TY_UNION) break;
            fidx++;
        }
        return;
    }
    skip_one_scalar_init_tok(cur, end_brace);
}

// Compute length of incomplete global array `int a[] = {1, 2, 3};`, `char s[] = "abc";`, `u"..."`, `U"..."`, `L"..."`, or brace-elided struct arrays!
__device__ inline uint32_t count_init_array_len(TokCursor cur, TuEnv& env, uint32_t elem_tid) {
    auto count_str_seq = [&](TokCursor sc, StrLitKind slk) -> uint32_t {
        uint32_t len = 1;
        while (sc.kind() == TK_STR) {
            const char* s = sc.tok_str();
            uint32_t l = sc.tok_len();
            uint32_t i = str_lit_prefix_len(s, l, sc.tok_flags());
            uint32_t end = (l > 0) ? (l - 1) : 0;
            while (i < end) {
                if (slk == SLK_CHAR16) {
                    uint32_t cp = (uint32_t)decode_utf8_or_escape(s, i, end, true);
                    len += (cp > 0xFFFFu) ? 2u : 1u;
                } else if (slk == SLK_WIDE || slk == SLK_CHAR32) {
                    decode_utf8_or_escape(s, i, end, true);
                    len++;
                } else {
                    if (s[i] == '\\') {
                        i++;
                        if (i < end && (s[i] == 'u' || s[i] == 'U')) {
                            uint32_t cp = (uint32_t)decode_escape_char(s, i, end);
                            len += (cp <= 0x7Fu) ? 1u : ((cp <= 0x7FFu) ? 2u : ((cp <= 0xFFFFu) ? 3u : 4u));
                        } else {
                            decode_escape_char(s, i, end);
                            len++;
                        }
                    } else { i++; len++; }
                }
            }
            sc.pos++;
        }
        return len;
    };
    if (cur.kind() == TK_STR) {
        StrLitKind slk = tok_str_seq_kind(cur);
        if (slk == SLK_NARROW && elem_tid < env.max_types) {
            uint8_t ek = env.types[elem_tid].kind;
            if (ek == TY_I32 || ek == TY_U32) slk = SLK_WIDE;
            else if (ek == TY_U16 || ek == TY_I16) slk = SLK_CHAR16;
        }
        return count_str_seq(cur, slk);
    }
    if (cur.kind() != TK_LBRACE) return 1;
    uint32_t end_brace = (cur.ts->d_match[cur.pos] != UINT32_MAX) ? cur.ts->d_match[cur.pos] : cur.end;
    cur.pos++;
    if (cur.pos < end_brace && cur.kind() == TK_STR && elem_tid < env.max_types) {
        uint8_t ek = env.types[elem_tid].kind;
        StrLitKind slk = tok_str_seq_kind(cur);
        if ((ek == TY_I8 || ek == TY_U8) && (slk == SLK_NARROW || slk == SLK_UTF8)) return count_str_seq(cur, slk);
        if ((ek == TY_U16 || ek == TY_I16) && slk == SLK_CHAR16) return count_str_seq(cur, SLK_CHAR16);
        if ((ek == TY_I32 || ek == TY_U32) && (slk == SLK_WIDE || slk == SLK_CHAR32)) return count_str_seq(cur, slk);
    }
    uint32_t max_idx = 0, idx = 0;
    while (cur.pos < end_brace) {
        uint32_t before = cur.pos;
        bool had_subdesig = false;
        if (cur.kind() == TK_LBRACK) {
            cur.pos++;
            idx = (uint32_t)parse_const_expr(cur, env, 0);
            if (cur.match(TK_ELLIPSIS)) {
                idx = (uint32_t)parse_const_expr(cur, env, 0);
            }
            cur.match(TK_RBRACK);
            while (cur.kind() == TK_DOT || cur.kind() == TK_LBRACK) {
                had_subdesig = true;
                if (cur.match(TK_DOT)) cur.pos++;
                else cur.skip_balanced(TK_LBRACK, TK_RBRACK);
            }
            cur.match(TK_ASSIGN);
        }
        if (elem_tid != UINT32_MAX && !had_subdesig) {
            skip_init_elem(cur, env, elem_tid, end_brace, 0);
        } else {
            skip_one_scalar_init_tok(cur, end_brace);
        }
        if (cur.pos < end_brace && cur.kind() == TK_COMMA) cur.pos++;
        idx++;
        if (idx > max_idx) max_idx = idx;
        if (cur.pos == before) cur.pos++;
    }
    return max_idx ? max_idx : 1;
}

// Compute extra trailing bytes needed for GNU C flexible array member initialization in a struct
// (e.g. `struct pid init_struct_pid = { ..., .numbers = { ... } };`, `struct { char c; char p[]; } a = { 'o', "wx" };`)!
static __device__ __noinline__ uint32_t struct_flex_extra_bytes(TokCursor ic, TuEnv& env, uint32_t struct_tid) {
    const TypeRec& vt = env.types[struct_tid];
    if (vt.kind != TY_STRUCT || vt.members_count == 0 || ic.kind() != TK_LBRACE) return 0;
    const FieldRec& last_f = env.fields[vt.members_start + vt.members_count - 1];
    const TypeRec& ft = env.types[last_f.type_id];
    if (ft.kind != TY_ARRAY || ft.is_complete || ft.array_len != 0) return 0;
    uint32_t esz = env.types[ft.base].size;
    if (esz == 0) return 0;
    uint32_t end_b = (ic.ts->d_match[ic.pos] != UINT32_MAX && ic.ts->d_match[ic.pos] < ic.end) ? ic.ts->d_match[ic.pos] : ic.end;
    ic.pos++; // consume '{'
    uint32_t fidx = 0;
    auto flex_bytes_from_cur = [&](TokCursor fc) -> uint32_t {
        uint32_t cnt = 0;
        if (fc.kind() == TK_LBRACE || fc.kind() == TK_STR) {
            cnt = count_init_array_len(fc, env, ft.base);
        } else {
            // Unbraced trailing elements for flexible array member
            while (fc.pos < end_b && fc.kind() != TK_RBRACE) {
                uint8_t k = fc.kind();
                if (k == TK_DOT || k == TK_LBRACK || (k == TK_IDENT && fc.kind(1) == TK_COLON)) break;
                uint32_t before = fc.pos;
                skip_init_elem(fc, env, ft.base, end_b, 0);
                cnt++;
                if (fc.pos < end_b && fc.kind() == TK_COMMA) fc.pos++;
                else break;
                if (fc.pos == before) break;
            }
        }
        uint32_t need_end = last_f.offset + cnt * esz;
        return (need_end > vt.size) ? (need_end - vt.size) : 0u;
    };
    while (ic.pos < end_b && ic.kind() != TK_RBRACE) {
        bool is_gnu_colon = (ic.kind() == TK_IDENT && ic.kind(1) == TK_COLON);
        if ((ic.kind() == TK_DOT && ic.kind(1) == TK_IDENT) || is_gnu_colon) {
            uint32_t id_off = is_gnu_colon ? 0u : 1u;
            if (!last_f.is_anon && ic.tok_val(id_off) == last_f.name_hash && ic.tok_len(id_off) == last_f.name_len &&
                dev_streq(ic.ts->d_src + ic.tok_off(id_off), ic.tok_len(id_off), tu_str_ptr(env, ic.ts->d_src, last_f.name_off), last_f.name_len)) {
                ic.pos += id_off + 1u;
                if (is_gnu_colon) ic.match(TK_COLON);
                else ic.match(TK_ASSIGN);
                return flex_bytes_from_cur(ic);
            }
            for (uint32_t k = 0; k < vt.members_count; k++) {
                const FieldRec& cf = env.fields[vt.members_start + k];
                if (!cf.is_anon && cf.name_hash == ic.tok_val(id_off) && cf.name_len == ic.tok_len(id_off) &&
                    dev_streq(tu_str_ptr(env, ic.ts->d_src, cf.name_off), cf.name_len, ic.ts->d_src + ic.tok_off(id_off), ic.tok_len(id_off))) {
                    fidx = k; break;
                }
            }
            if (is_gnu_colon) {
                ic.pos += 2u;
            } else {
                while (ic.pos < end_b && ic.kind() != TK_ASSIGN && ic.kind() != TK_COMMA && ic.kind() != TK_RBRACE) {
                    if (ic.kind() == TK_LBRACK) ic.skip_balanced(TK_LBRACK, TK_RBRACK);
                    else ic.pos++;
                }
                ic.match(TK_ASSIGN);
            }
        } else {
            while (fidx < vt.members_count && field_is_unnamed_bitfield(env, env.fields[vt.members_start + fidx])) fidx++;
            if (fidx == vt.members_count - 1) {
                return flex_bytes_from_cur(ic);
            }
        }
        if (fidx < vt.members_count) {
            const FieldRec& cf = env.fields[vt.members_start + fidx];
            skip_init_elem(ic, env, cf.bit_width > 0 ? UINT32_MAX : cf.type_id, end_b, 0);
            if (ic.pos < end_b && ic.kind() == TK_COMMA) ic.pos++;
        } else {
            skip_one_scalar_init_tok(ic, end_b);
            if (ic.pos < end_b && ic.kind() == TK_COMMA) ic.pos++;
        }
        fidx++;
    }
    return 0;
}

