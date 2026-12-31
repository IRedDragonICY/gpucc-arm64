#pragma once
#include "backend/shared/c_type_parser.cuh"

static __device__ __noinline__ void emit_global_init(
    TokCursor& cur, TuEnv& env, uint32_t data_off, uint32_t tid, int depth,
    uint8_t target_sec = SEC_DATA, const LocalTypedefTable* ltabs = nullptr);
__device__ inline uint32_t count_init_array_len(TokCursor cur, TuEnv& env);

// ============================================================
// Global Constant / Aggregate / Designated Initializer Emitter (.data / .rela.data)
// ============================================================
struct GlobalInitVal {
    int64_t  ival;
    double   fval;
    bool     is_float;
    bool     has_reloc;
    uint32_t reloc_target;
    uint8_t  reloc_tkind;
};

__device__ inline uint32_t emit_string_to_rodata(TokCursor& cur, TuEnv& env, uint32_t& out_str_len) {
    // Handles adjacent C99 string literal concatenation: "hello " "world"
    uint32_t save = cur.pos;
    uint32_t total = 0;
    while (cur.kind() == TK_STR) {
        const char* s = cur.tok_str();
        uint32_t l = cur.tok_len();
        uint32_t i = (cur.tok_flags() & TF_WIDE) ? 2 : 1;
        uint32_t end = (l > 0) ? (l - 1) : 0;
        while (i < end) {
            if (s[i] == '\\') { i++; decode_escape_char(s, i, end); }
            else i++;
            total++;
        }
        cur.pos++;
    }
    uint32_t off = tu_alloc_rodata(env, total + 1, 1);
    cur.pos = save;
    uint32_t w = 0;
    while (cur.kind() == TK_STR) {
        const char* s = cur.tok_str();
        uint32_t l = cur.tok_len();
        uint32_t i = (cur.tok_flags() & TF_WIDE) ? 2 : 1;
        uint32_t end = (l > 0) ? (l - 1) : 0;
        while (i < end) {
            int ch = (s[i] == '\\') ? (i++, decode_escape_char(s, i, end)) : (unsigned char)s[i++];
            if (off + w < env.rodata_cap) env.rodata[off + w] = (uint8_t)ch;
            w++;
        }
        cur.pos++;
    }
    if (off + w < env.rodata_cap) env.rodata[off + w] = 0;
    out_str_len = total + 1;
    return off;
}

static __device__ __noinline__ GlobalInitVal eval_global_scalar_init(TokCursor& cur, TuEnv& env, int depth, const LocalTypedefTable* ltabs = nullptr) {
    GlobalInitVal res{};
    if (depth > 20) return res;

    // Strip leading casts like (void*)0 or (const char*)"foo" or ((void *)&sysctl_vals[1]) AND grouping parens!
    uint32_t outer_save = cur.pos;
    int outer_parens = 0;
    while (cur.kind() == TK_LPAREN) {
        TokCursor probe{cur.ts, cur.pos + 1, cur.end};
        if (is_type_start(probe, env, ltabs)) {
            cur.pos++;
            parse_type_name(cur, env, depth + 1, ltabs);
            cur.match(TK_RPAREN);
            continue;
        }
        cur.pos++;
        outer_parens++;
    }

    if (cur.kind() == TK_STR) {
        uint32_t slen = 0;
        uint32_t roff = emit_string_to_rodata(cur, env, slen);
        res.has_reloc = true;
        res.reloc_target = roff;
        res.reloc_tkind = REL_RODATA;
        while (outer_parens > 0 && cur.match(TK_RPAREN)) outer_parens--;
        if (cur.match(TK_PLUS)) res.ival = parse_const_expr(cur, env, depth + 1);
        return res;
    }
    if (cur.kind() == TK_AMP || cur.kind() == TK_IDENT) {
        bool had_amp = (cur.kind() == TK_AMP);
        uint32_t save = cur.pos;
        int inner_parens = 0;
        if (had_amp) {
            cur.pos++;
            while (cur.kind() == TK_LPAREN) {
                TokCursor tp{cur.ts, cur.pos + 1, cur.end, cur.dscr};
                if (is_type_start(tp, env, ltabs)) {
                    TokCursor pr = tp;
                    uint32_t clit_tid = parse_type_name(pr, env, depth + 1, ltabs);
                    if (pr.match(TK_RPAREN)) {
                        if (pr.kind() == TK_LBRACE) {
                            // File-scope compound literal address: `&(struct T){ ... }`!
                            cur.pos = pr.pos;
                            if (env.types[clit_tid].kind == TY_ARRAY && !env.types[clit_tid].is_complete) {
                                uint32_t cnt = count_init_array_len(cur, env);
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
        }
        if (cur.kind() == TK_IDENT) {
            int32_t sid = -1;
            if (ltabs) {
                int32_t li = ltabs->find_local_var(cur.ts->d_src, cur.tok_val(), cur.tok_str(), cur.tok_len());
                if (li >= 0 && ltabs->locals[li].kind == 1) sid = ltabs->locals[li].rbp_off;
            }
            if (sid < 0) sid = tu_find_sym(env, cur.ts->d_src, env.sym_hash, cur.tok_val(), cur.tok_str(), cur.tok_len());
            if (sid >= 0 && (env.syms[sid].kind == SYM_VAR || env.syms[sid].kind == SYM_FUNC)) {
                cur.pos++;
                res.has_reloc = true;
                res.reloc_target = (uint32_t)sid;
                res.reloc_tkind = REL_SYM;
                int64_t add = 0;
                // Handle &(n).entry, &((n).work).entry, &(s.field), &arr[idx], or sym + N!
                uint32_t ctid = env.syms[sid].type_id;
                if (ctid >= env.max_types) ctid = TID_VOIDPTR;
                while (cur.pos < cur.end) {
                    if (inner_parens > 0 && cur.match(TK_RPAREN)) {
                        inner_parens--;
                        continue;
                    }
                    if (cur.match(TK_LBRACK)) {
                        int64_t idx = parse_const_expr(cur, env, depth + 1);
                        cur.match(TK_RBRACK);
                        uint32_t esz = (env.types[ctid].kind == TY_ARRAY || env.types[ctid].kind == TY_PTR) ? env.types[env.types[ctid].base].size : 1;
                        if (env.types[ctid].kind == TY_ARRAY || env.types[ctid].kind == TY_PTR) ctid = env.types[ctid].base;
                        add += idx * (int64_t)esz;
                    } else if (cur.match(TK_DOT) && cur.kind() == TK_IDENT) {
                        ensure_type_complete(env, cur.ts, ctid, cur.dscr, 0);
                        FieldRec f{}; uint32_t ex = 0;
                        if (tu_find_field(env, cur.ts->d_src, ctid, cur.tok_val(), cur.tok_str(), cur.tok_len(), f, ex)) {
                            add += (int64_t)(f.offset + ex);
                            ctid = f.type_id;
                        }
                        cur.pos++;
                    } else break;
                }
                while (inner_parens > 0 && cur.match(TK_RPAREN)) inner_parens--;
                while (outer_parens > 0 && cur.match(TK_RPAREN)) outer_parens--;
                if (cur.match(TK_PLUS)) {
                    int64_t n = parse_const_expr(cur, env, depth + 1);
                    uint32_t scale = (!had_amp && env.types[ctid].kind == TY_ARRAY) ? env.types[env.types[ctid].base].size : 1;
                    add += n * (int64_t)scale;
                } else if (cur.match(TK_MINUS)) {
                    int64_t n = parse_const_expr(cur, env, depth + 1);
                    uint32_t scale = (!had_amp && env.types[ctid].kind == TY_ARRAY) ? env.types[env.types[ctid].base].size : 1;
                    add -= n * (int64_t)scale;
                }
                res.ival = add;
                return res;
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

    // Not a string or symbol-address reloc -> rewind outer parens/casts so parse_const_expr sees full expression!
    cur.pos = outer_save;

    // Float literal (possibly negated)
    if (cur.kind() == TK_FLOAT || ((cur.kind() == TK_MINUS || cur.kind() == TK_PLUS) && cur.kind(1) == TK_FLOAT)) {
        bool neg = false;
        if (cur.kind() == TK_MINUS) { neg = true; cur.pos++; }
        else if (cur.kind() == TK_PLUS) { cur.pos++; }
        uint64_t bits = cur.tok_val();
        double dv = 0; memcpy(&dv, &bits, 8);
        if (neg) dv = -dv;
        cur.pos++;
        res.is_float = true;
        res.fval = dv;
        res.ival = (int64_t)dv;
        return res;
    }

    res.ival = parse_const_expr(cur, env, depth + 1);
    return res;
}

__device__ inline void write_data_scalar(TuEnv& env, uint32_t data_off, uint32_t tid, const GlobalInitVal& v, uint8_t target_sec = SEC_DATA) {
    const TypeRec& t = env.types[tid];
    uint8_t* dst = env.data + data_off;
    if (data_off + t.size > env.data_cap) return;

    if (v.has_reloc && (t.size == 8 || t.size == 4)) {
        uint32_t ridx = env.single_threaded ? (env.num_data_relocs++) : atomicAdd(&env.num_data_relocs, 1u);
        if (ridx < env.max_data_relocs) {
            uint8_t rtype = (t.size == 8) ? R_X86_64_64 : R_X86_64_32S;
            env.data_relocs[ridx] = {data_off, v.reloc_target, (int32_t)v.ival, rtype, v.reloc_tkind, target_sec, 0};
        }
        for (uint32_t i = 0; i < t.size; i++) dst[i] = 0;
        return;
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

static __device__ __noinline__ void emit_global_init(TokCursor& cur, TuEnv& env, uint32_t data_off, uint32_t tid, int depth, uint8_t target_sec, const LocalTypedefTable* ltabs) {
    if (depth > 16) return;
    ensure_type_complete(env, cur.ts, tid, cur.dscr, 0);
    // Strip C99 compound literal prefix `(raw_spinlock_t){...}` AND parenthesized `((kernel_cap_t){...})`!
    const TypeRec& t = env.types[tid];
    int clit_parens = 0;
    if (cur.kind() == TK_LPAREN && (ty_is_agg(t) || t.kind == TY_ARRAY)) {
        TokCursor probe{cur.ts, cur.pos, cur.end, cur.dscr};
        int np = 0;
        while (probe.kind() == TK_LPAREN) {
            TokCursor tp{probe.ts, probe.pos + 1, probe.end, probe.dscr};
            if (is_type_start(tp, env)) {
                probe.pos++;
                parse_type_name(probe, env, depth + 1);
                if (probe.match(TK_RPAREN) && probe.kind() == TK_LBRACE) {
                    uint32_t lb_pos = probe.pos;
                    probe.skip_balanced(TK_LBRACE, TK_RBRACE);
                    bool ok_p = true;
                    for (int pk = 0; pk < np; pk++) {
                        if (!probe.match(TK_RPAREN)) { ok_p = false; break; }
                    }
                    uint8_t ak = probe.kind();
                    if (ok_p && (ak == TK_COMMA || ak == TK_RBRACE || ak == TK_SEMI || ak == TK_EOF)) {
                        cur.pos = lb_pos;
                        clit_parens = np;
                    }
                }
                break;
            }
            probe.pos++;
            np++;
        }
    }

    // String literal initializing char[]
    if (t.kind == TY_ARRAY && (env.types[t.base].kind == TY_I8 || env.types[t.base].kind == TY_U8) && cur.kind() == TK_STR) {
        uint32_t w = 0;
        while (cur.kind() == TK_STR) {
            const char* s = cur.tok_str();
            uint32_t l = cur.tok_len();
            uint32_t i = (cur.tok_flags() & TF_WIDE) ? 2 : 1;
            uint32_t end = (l > 0) ? (l - 1) : 0;
            while (i < end) {
                int ch = (s[i] == '\\') ? (i++, decode_escape_char(s, i, end)) : (unsigned char)s[i++];
                if (w < t.size && data_off + w < env.data_cap) env.data[data_off + w] = (uint8_t)ch;
                w++;
            }
            cur.pos++;
        }
        return;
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
                if (off + et.size <= env.data_cap) {
                    uint8_t* dst = env.data + off;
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
                if (off + et.size <= env.data_cap) {
                    uint8_t* dst = env.data + off;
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
        if (t.kind == TY_ARRAY) {
            const TypeRec& et = env.types[t.base];
            uint32_t esz = et.size;
            bool elem_is_int = ty_is_int(et) && esz > 0 && esz <= 8;
            bool elem_is_flat_struct = (et.kind == TY_STRUCT && et.members_count > 0 && et.members_count <= 8);
            if (elem_is_flat_struct) {
                for (uint32_t k = 0; k < et.members_count; k++) {
                    const FieldRec& f = env.fields[et.members_start + k];
                    if (f.bit_width > 0 || !ty_is_int(env.types[f.type_id])) { elem_is_flat_struct = false; break; }
                }
            }
            uint32_t idx = 0;
            // Tight register-only inner loop for flat integer literal arrays (metasound_data.h, dcadata.c, vvc/data.c!)
            if (elem_is_int && (esz == 1 || esz == 2 || esz == 4 || esz == 8)) {
                const uint8_t*  kinds = cur.kinds;
                const uint64_t* vals  = cur.vals;
                uint32_t p = cur.pos, end_p = cur.end;
                uint32_t alen = t.is_complete ? t.array_len : UINT32_MAX;
                bool is_bool = (et.kind == TY_BOOL);
                uint8_t* dbase = env.data;
                uint32_t dcap  = env.data_cap;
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
                uint8_t* dbase = env.data;
                uint32_t dcap  = env.data_cap;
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
                        emit_global_init(cur, env, cur_off, cur_tid, depth + 1, target_sec, ltabs);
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
                        emit_global_init(cur, env, data_off + ri * esz, t.base, depth + 1, target_sec, ltabs);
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
                            emit_global_init(cur, env, eoff, t.base, depth + 1, target_sec, ltabs);
                        }
                    } else {
                        emit_global_init(cur, env, eoff, t.base, depth + 1, target_sec, ltabs);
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
            while (cur.pos < cur.end && cur.kind() != TK_RBRACE) {
                if (cur.kind() == TK_DOT) {
                    cur.pos++;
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
                        cur.match(TK_ASSIGN);
                        if (bw > 0) {
                            GlobalInitVal v = eval_global_scalar_init(cur, env, depth + 1, ltabs);
                            uint64_t mask = (bw >= 64) ? ~0ULL : ((1ULL << bw) - 1ULL);
                            uint64_t bits = ((uint64_t)v.ival & mask) << bo;
                            uint32_t fsz = env.types[cur_tid].size;
                            for (uint32_t b = 0; b < fsz && cur_off + b < env.data_cap; b++)
                                env.data[cur_off + b] |= (uint8_t)((bits >> (b * 8)) & 0xFF);
                        } else {
                            emit_global_init(cur, env, cur_off, cur_tid, depth + 1, target_sec, ltabs);
                        }
                        if (!cur.match(TK_COMMA)) break;
                        continue;
                    }
                    cur.match(TK_ASSIGN);
                }
                if (fidx < t.members_count) {
                    const FieldRec& f = env.fields[t.members_start + fidx];
                    if (f.bit_width > 0) {
                        GlobalInitVal v = eval_global_scalar_init(cur, env, depth + 1, ltabs);
                        uint64_t mask = (f.bit_width >= 64) ? ~0ULL : ((1ULL << f.bit_width) - 1ULL);
                        uint64_t bits = ((uint64_t)v.ival & mask) << f.bit_offset;
                        uint32_t fsz = env.types[f.type_id].size;
                        for (uint32_t b = 0; b < fsz && data_off + f.offset + b < env.data_cap; b++) {
                            env.data[data_off + f.offset + b] |= (uint8_t)((bits >> (b * 8)) & 0xFF);
                        }
                    } else if (!try_fast_int(data_off + f.offset, f.type_id)) {
                        emit_global_init(cur, env, data_off + f.offset, f.type_id, depth + 1, target_sec, ltabs);
                    }
                    fidx++;
                } else {
                    if (cur.kind() == TK_LBRACE) cur.skip_balanced(TK_LBRACE, TK_RBRACE);
                    else eval_global_scalar_init(cur, env, depth + 1, ltabs);
                }
                if (!cur.match(TK_COMMA)) break;
            }
        } else {
            // Scalar wrapped in { val }
            if (cur.kind() != TK_RBRACE) {
                if (!try_fast_int(data_off, tid)) {
                    GlobalInitVal v = eval_global_scalar_init(cur, env, depth + 1, ltabs);
                    write_data_scalar(env, data_off, tid, v, target_sec);
                }
            }
        }
        if (rbrace_end != UINT32_MAX) cur.pos = rbrace_end;
        else cur.match(TK_RBRACE);
        while (clit_parens > 0 && cur.match(TK_RPAREN)) clit_parens--;
        return;
    }

    if (ty_is_scalar(t)) {
        GlobalInitVal v = eval_global_scalar_init(cur, env, depth + 1, ltabs);
        write_data_scalar(env, data_off, tid, v, target_sec);
    }
}

// Compute length of incomplete global array `int a[] = {1, 2, 3};` or `char s[] = "abc";`
__device__ inline uint32_t count_init_array_len(TokCursor cur, TuEnv& env) {
    if (cur.kind() == TK_STR) {
        uint32_t len = 1;
        while (cur.kind() == TK_STR) {
            const char* s = cur.tok_str();
            uint32_t l = cur.tok_len();
            uint32_t i = (cur.tok_flags() & TF_WIDE) ? 2 : 1;
            uint32_t end = (l > 0) ? (l - 1) : 0;
            while (i < end) {
                if (s[i] == '\\') { i++; decode_escape_char(s, i, end); }
                else i++;
                len++;
            }
            cur.pos++;
        }
        return len;
    }
    if (cur.kind() != TK_LBRACE) return 1;
    uint32_t end_brace = (cur.ts->d_match[cur.pos] != UINT32_MAX) ? cur.ts->d_match[cur.pos] : cur.end;
    cur.pos++;
    uint32_t max_idx = 0, idx = 0;
    while (cur.pos < end_brace) {
        if (cur.kind() == TK_LBRACK) {
            cur.pos++;
            idx = (uint32_t)parse_const_expr(cur, env, 0);
            if (cur.match(TK_ELLIPSIS)) {
                idx = (uint32_t)parse_const_expr(cur, env, 0);
            }
            cur.match(TK_RBRACK);
            while (cur.kind() == TK_DOT || cur.kind() == TK_LBRACK) {
                if (cur.match(TK_DOT)) cur.pos++;
                else cur.skip_balanced(TK_LBRACK, TK_RBRACK);
            }
            cur.match(TK_ASSIGN);
        }
        // Skip one element at brace/paren depth 0 relative to this brace
        int pdepth = 0;
        while (cur.pos < end_brace) {
            uint8_t k = cur.kind();
            if (k == TK_LBRACE) { cur.skip_balanced(TK_LBRACE, TK_RBRACE); continue; }
            if (k == TK_LPAREN) { pdepth++; cur.pos++; continue; }
            if (k == TK_RPAREN) { if (pdepth > 0) pdepth--; cur.pos++; continue; }
            if (k == TK_COMMA && pdepth == 0) { cur.pos++; break; }
            cur.pos++;
        }
        idx++;
        if (idx > max_idx) max_idx = idx;
    }
    return max_idx ? max_idx : 1;
}

// Compute extra trailing bytes needed for GNU C flexible array member initialization in a struct
// (e.g. `struct pid init_struct_pid = { ..., .numbers = { { .nr = 0, .ns = &init_pid_ns } } };`)!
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
    while (ic.pos < end_b && ic.kind() != TK_RBRACE) {
        if (ic.kind() == TK_DOT && ic.kind(1) == TK_IDENT) {
            if (!last_f.is_anon && ic.tok_val(1) == last_f.name_hash && ic.tok_len(1) == last_f.name_len &&
                dev_streq(ic.ts->d_src + ic.tok_off(1), ic.tok_len(1), tu_str_ptr(env, ic.ts->d_src, last_f.name_off), last_f.name_len)) {
                ic.pos += 2;
                ic.match(TK_ASSIGN);
                if (ic.kind() == TK_LBRACE) {
                    uint32_t cnt = count_init_array_len(ic, env);
                    return cnt * esz;
                }
                return 0;
            }
            while (ic.pos < end_b && ic.kind() != TK_ASSIGN && ic.kind() != TK_COMMA && ic.kind() != TK_RBRACE) {
                if (ic.kind() == TK_LBRACK) ic.skip_balanced(TK_LBRACK, TK_RBRACK);
                else ic.pos++;
            }
            ic.match(TK_ASSIGN);
        } else if (fidx == vt.members_count - 1 && ic.kind() == TK_LBRACE) {
            uint32_t cnt = count_init_array_len(ic, env);
            return cnt * esz;
        }
        int pd = 0;
        while (ic.pos < end_b && ic.kind() != TK_RBRACE) {
            uint8_t k = ic.kind();
            if (k == TK_LBRACE) { ic.skip_balanced(TK_LBRACE, TK_RBRACE); continue; }
            if (k == TK_LPAREN) { pd++; ic.pos++; continue; }
            if (k == TK_RPAREN) { if (pd > 0) pd--; ic.pos++; continue; }
            if (k == TK_COMMA && pd == 0) { ic.pos++; break; }
            ic.pos++;
        }
        fidx++;
    }
    return 0;
}

