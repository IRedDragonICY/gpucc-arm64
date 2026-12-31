#pragma once
#include "backend/shared/const_eval.cuh"

// ============================================================
// Struct / Union / Enum Parser + Bitfield Layout (SysV AMD64)
// ============================================================
static __device__ __noinline__ uint32_t parse_enum_spec(TokCursor& cur, TuEnv& env, int depth) {
    const uint8_t*  kinds = cur.kinds;
    const uint64_t* tvals = cur.vals;
    uint32_t pos = cur.pos + 1; // consume 'enum'
    uint32_t end = cur.end;
    uint16_t df = 0, da = 0;
    if (pos < end) {
        uint8_t ak = __ldg(kinds + pos);
        if (ak == TK_ATTRIBUTE || ak == TK_EXTENSION || ak == TK_NORETURN || ak == TK_THREAD || ak == TK_ALIGNAS || ak == TK_ASM) {
            cur.pos = pos; skip_gnu_attrs(cur, env, df, da); pos = cur.pos;
        }
    }

    uint32_t enum_tid = TID_I32;
    if (pos < end && __ldg(kinds + pos) == TK_IDENT) {
        uint64_t h   = __ldg(tvals + pos);
        uint32_t off = __ldg(cur.offs + pos);
        uint32_t len = __ldg(cur.lens + pos);
        pos++;
        if (!tu_lookup_tag_tid(env, cur.src, h, cur.src + off, len, enum_tid)) {
            TypeRec tr{};
            tr.kind = TY_ENUM; tr.is_complete = 1; tr.size = 4; tr.align = 4;
            enum_tid = tu_alloc_type(env, tr);
            SymRec sr{};
            sr.name_hash = h; sr.name_off = off; sr.name_len = len;
            sr.type_id = enum_tid; sr.kind = SYM_TAG; sr.is_defined = 1;
            tu_add_sym(env, env.tag_hash, sr);
        }
    }

    if (pos < end && __ldg(kinds + pos) == TK_LBRACE) {
        pos++;
        int64_t next_val = 0;
        bool has_neg = false;
        int64_t min_val = 0;
        uint64_t max_pos = 0;
        while (pos < end && __ldg(kinds + pos) != TK_RBRACE) {
            uint32_t before = pos;
            if (__ldg(kinds + pos) == TK_IDENT) {
                uint64_t h   = __ldg(tvals + pos);
                uint32_t off = __ldg(cur.offs + pos);
                uint32_t len = __ldg(cur.lens + pos);
                pos++;
                if (pos < end) {
                    uint8_t ak = __ldg(kinds + pos);
                    if (ak == TK_ATTRIBUTE || ak == TK_EXTENSION || ak == TK_NORETURN || ak == TK_THREAD || ak == TK_ALIGNAS || ak == TK_ASM) {
                        uint16_t ef = 0, ea = 0;
                        cur.pos = pos; skip_gnu_attrs(cur, env, ef, ea); pos = cur.pos;
                    }
                }
                if (pos < end && __ldg(kinds + pos) == TK_ASSIGN) {
                    pos++;
                    // Inline 90% fast-path for `= INT` / `= -INT` (zero __noinline__ parse_const_expr call!)
                    uint8_t vk0 = (pos < end) ? __ldg(kinds + pos) : TK_EOF;
                    uint8_t vk1 = (pos + 1 < end) ? __ldg(kinds + pos + 1) : TK_EOF;
                    if (vk0 == TK_INT && (vk1 == TK_COMMA || vk1 == TK_RBRACE)) {
                        next_val = (int64_t)__ldg(tvals + pos);
                        pos++;
                    } else if (vk0 == TK_MINUS && vk1 == TK_INT && pos + 2 < end &&
                               (__ldg(kinds + pos + 2) == TK_COMMA || __ldg(kinds + pos + 2) == TK_RBRACE)) {
                        next_val = -(int64_t)__ldg(tvals + pos + 1);
                        pos += 2;
                    } else {
                        cur.pos = pos;
                        next_val = parse_const_expr(cur, env, depth + 1);
                        pos = cur.pos;
                        // Defensive recovery: skip any unconsumed tokens up to top-level ',' or '}'
                        int pd = 0, bd = 0, br = 0;
                        while (pos < end) {
                            uint8_t ek = __ldg(kinds + pos);
                            if (pd == 0 && bd == 0 && br == 0 && (ek == TK_COMMA || ek == TK_RBRACE)) break;
                            if (ek == TK_LPAREN) pd++;
                            else if (ek == TK_RPAREN) { if (pd > 0) pd--; }
                            else if (ek == TK_LBRACK) br++;
                            else if (ek == TK_RBRACK) { if (br > 0) br--; }
                            else if (ek == TK_LBRACE) bd++;
                            else if (ek == TK_RBRACE) { if (bd > 0) bd--; else break; }
                            pos++;
                        }
                    }
                }
                if (next_val < 0) { has_neg = true; if (next_val < min_val) min_val = next_val; }
                else if ((uint64_t)next_val > max_pos) max_pos = (uint64_t)next_val;
                SymRec es{};
                es.name_hash = h; es.name_off = off; es.name_len = len;
                es.type_id = TID_I32; es.kind = SYM_ENUMVAL; es.val = next_val; es.is_defined = 1;
                tu_add_sym(env, env.sym_hash, es);
                next_val++;
            }
            if (pos < end && __ldg(kinds + pos) == TK_COMMA) {
                pos++;
            } else {
                if (pos == before) pos++;
                break;
            }
        }
        if (pos < end && __ldg(kinds + pos) == TK_RBRACE) pos++;
        if (pos < end) {
            uint8_t ak = __ldg(kinds + pos);
            if (ak == TK_ATTRIBUTE || ak == TK_EXTENSION || ak == TK_NORETURN || ak == TK_THREAD || ak == TK_ALIGNAS || ak == TK_ASM) {
                cur.pos = pos; skip_gnu_attrs(cur, env, df, da); pos = cur.pos;
            }
        }
        bool is_packed = (df & SF_PACKED) != 0;
        bool need_64 = (max_pos > 0xFFFFFFFFULL) || (min_val < -2147483648LL);
        if ((is_packed || need_64) && enum_tid < TID_FIRST_CUSTOM) {
            TypeRec tr{};
            tr.kind = TY_ENUM; tr.is_complete = 1; tr.size = 4; tr.align = 4;
            enum_tid = tu_alloc_type(env, tr);
        }
        if (enum_tid >= TID_FIRST_CUSTOM) {
            TypeRec& et = env.types[enum_tid];
            if (is_packed) {
                if (!has_neg) {
                    et.is_unsigned = 1;
                    if (max_pos <= 0xFFULL) { et.size = 1; et.align = 1; }
                    else if (max_pos <= 0xFFFFULL) { et.size = 2; et.align = 2; }
                    else if (max_pos <= 0xFFFFFFFFULL) { et.size = 4; et.align = 4; }
                    else { et.size = 8; et.align = 8; }
                } else {
                    et.is_unsigned = 0;
                    if (min_val >= -128 && max_pos <= 127) { et.size = 1; et.align = 1; }
                    else if (min_val >= -32768 && max_pos <= 32767) { et.size = 2; et.align = 2; }
                    else if (min_val >= -2147483648LL && max_pos <= 2147483647ULL) { et.size = 4; et.align = 4; }
                    else { et.size = 8; et.align = 8; }
                }
            } else {
                if (need_64) { et.size = 8; et.align = 8; }
                if (!has_neg && max_pos > 0x7FFFFFFFULL) et.is_unsigned = 1;
            }
            if (da > et.align) et.align = da;
        }
    }
    cur.pos = pos;
    return enum_tid;
}

// Consume preserved `#pragma pack(...)` directive (returns true if consumed)
__device__ inline bool try_parse_pragma_pack(TokCursor& cur, TuEnv& env) {
    if (cur.kind() != TK_HASH || cur.kind(1) != TK_IDENT || cur.tok_len(1) != 6 ||
        cur.tok_val(1) != fnv1a_cstr("pragma")) return false;
    cur.pos += 2;
    if (cur.kind() == TK_IDENT && cur.tok_len() == 4 && cur.tok_val() == fnv1a_cstr("pack")) {
        cur.pos++;
        if (cur.match(TK_LPAREN)) {
            if (cur.kind() == TK_RPAREN) {
                env.pack_align = 0;
            } else if (cur.kind() == TK_INT) {
                env.pack_align = (uint8_t)cur.tok_val();
                cur.pos++;
            } else if (cur.kind() == TK_IDENT) {
                if (cur.tok_len() == 4 && cur.tok_val() == fnv1a_cstr("push")) {
                    cur.pos++;
                    if (env.pack_sp < 8) env.pack_stk[env.pack_sp++] = env.pack_align;
                    if (cur.match(TK_COMMA) && cur.kind() == TK_INT) {
                        env.pack_align = (uint8_t)cur.tok_val();
                        cur.pos++;
                    }
                } else if (cur.tok_len() == 3 && cur.tok_val() == fnv1a_cstr("pop")) {
                    cur.pos++;
                    env.pack_align = (env.pack_sp > 0) ? env.pack_stk[--env.pack_sp] : 0;
                    if (cur.match(TK_COMMA) && cur.kind() == TK_INT) {
                        env.pack_align = (uint8_t)cur.tok_val();
                        cur.pos++;
                    }
                }
            }
            while (cur.pos < cur.end && cur.kind() != TK_RPAREN) cur.pos++;
            cur.match(TK_RPAREN);
        }
    }
    return true;
}

// Shared SysV AMD64 struct/union byte & bitfield layout helper (used by Phase 3A, on-demand, AND Phase 3B-Layout!)
__device__ inline bool layout_struct_fields_dev(
    TuEnv& env, uint32_t tid, bool is_union, bool packed, uint16_t salign, bool force_complete,
    uint8_t pack_align = 0, const DeferredStructDef* d_def_structs = nullptr, uint8_t pass_tag = 0)
{
    TypeRec& st = env.types[tid];
    uint32_t fstart = st.members_start;
    uint32_t nf     = st.members_count;

    // Helper: in parallel Phase 3B-Layout (d_def_structs != nullptr, pass_tag >= 2), a deferred dependency
    // is ONLY considered ready if it completed in an EARLIER kernel launch (1 <= done < pass_tag)!
    // That guarantees 100% L1/L2 coherence across all SMs with zero atomics and zero races!
    auto dep_ready = [&](const TypeRec& tr) -> bool {
        if (tr.kind != TY_STRUCT && tr.kind != TY_UNION) return true;
        if (d_def_structs && pass_tag >= 2u) {
            if (tr.base == 0u) return true;
            uint8_t dd = d_def_structs[tr.base - 1u].done;
            return (dd >= 1u && dd < pass_tag);
        }
        return tr.is_complete || tr.base == 0u;
    };

    // Pass A: Verify ALL field dependencies are ready BEFORE mutating any array sizes or field offsets!
    if (!force_complete) {
        for (uint32_t i = 0; i < nf && fstart + i < env.max_fields; i++) {
            uint32_t ftid = env.fields[fstart + i].type_id;
            if (ftid >= env.max_types) continue;
            const TypeRec& ft = env.types[ftid];
            if (ft.kind == TY_STRUCT || ft.kind == TY_UNION) {
                if (!dep_ready(ft)) return false;
            } else if (ft.kind == TY_ARRAY) {
                uint32_t cur_t = ftid;
                int cn = 0;
                while (cn < 8 && cur_t < env.max_types && env.types[cur_t].kind == TY_ARRAY) {
                    cur_t = env.types[cur_t].base;
                    cn++;
                }
                if (cur_t < env.max_types && !dep_ready(env.types[cur_t])) return false;
            }
        }
    }

    // Pass B: Refresh array sizes & alignments bottom-up now that all element types are guaranteed complete!
    for (uint32_t i = 0; i < nf && fstart + i < env.max_fields; i++) {
        uint32_t ftid = env.fields[fstart + i].type_id;
        if (ftid >= env.max_types || env.types[ftid].kind != TY_ARRAY) continue;
        uint32_t chain[8];
        int cn = 0;
        uint32_t cur_t = ftid;
        while (cn < 8 && cur_t < env.max_types && env.types[cur_t].kind == TY_ARRAY) {
            chain[cn++] = cur_t;
            cur_t = env.types[cur_t].base;
        }
        if (cur_t < env.max_types) {
            for (int c = cn - 1; c >= 0; c--) {
                TypeRec& at = env.types[chain[c]];
                const TypeRec& bt = env.types[at.base];
                at.align = bt.align ? bt.align : 1;
                if (at.is_complete) at.size = bt.size * at.array_len;
            }
        }
    }

    uint32_t cur_off = 0;
    uint32_t cur_bit = 0;
    uint32_t max_align = (salign > 0) ? salign : 1;
    uint32_t max_size = 0;

    for (uint32_t i = 0; i < nf && fstart + i < env.max_fields; i++) {
        FieldRec& f = env.fields[fstart + i];
        const TypeRec& ft = env.types[f.type_id];
        uint32_t field_align_ov = f.offset;
        bool field_packed = packed || ((f.pad & 1) != 0);
        f.pad = 0;
        uint32_t fal = field_packed ? 1 : (ft.align ? ft.align : 1);
        if (field_align_ov > fal) fal = field_align_ov;
        if (pack_align > 0 && fal > pack_align) fal = pack_align;
        uint32_t fsz = ft.size;
        if (fal > max_align) max_align = fal;

        if (is_union) {
            f.offset = 0;
            f.bit_offset = 0;
            if (f.bit_width == 255) f.bit_width = 0;
            if (fsz > max_size) max_size = fsz;
        } else {
            if (f.bit_width != 0) {
                uint32_t unit_bits = (fsz > 0 ? fsz : 4) * 8;
                if (f.bit_width == 255) {
                    if (cur_bit > 0) { cur_off += (cur_bit + 7) / 8; cur_bit = 0; }
                    cur_off = (cur_off + fal - 1) & ~(fal - 1);
                    f.offset = cur_off; f.bit_offset = 0; f.bit_width = 0;
                } else {
                    uint32_t bw = f.bit_width;
                    uint32_t total_bit = cur_off * 8 + cur_bit;
                    uint32_t unit_start_bit = (total_bit / unit_bits) * unit_bits;
                    if (!packed && pack_align != 1 && (total_bit + bw > unit_start_bit + unit_bits)) {
                        total_bit = unit_start_bit + unit_bits;
                    }
                    uint32_t base_byte = (total_bit / unit_bits) * (unit_bits / 8);
                    f.offset = base_byte;
                    f.bit_offset = (uint8_t)(total_bit - base_byte * 8);
                    total_bit += bw;
                    cur_off = total_bit / 8;
                    cur_bit = total_bit % 8;
                }
            } else {
                if (cur_bit > 0) { cur_off += (cur_bit + 7) / 8; cur_bit = 0; }
                cur_off = (cur_off + fal - 1) & ~(fal - 1);
                f.offset = cur_off;
                f.bit_offset = 0;
                cur_off += fsz;
            }
        }
    }

    if (!is_union) {
        if (cur_bit > 0) cur_off += (cur_bit + 7) / 8;
        max_size = (cur_off + max_align - 1) & ~(max_align - 1);
    } else {
        max_size = (max_size + max_align - 1) & ~(max_align - 1);
    }

    st.kind        = is_union ? TY_UNION : TY_STRUCT;
    st.is_packed   = packed ? 1 : 0;
    st.align       = (uint16_t)max_align;
    st.size        = max_size;
    if (!d_def_structs) st.base = 0;
    st.is_complete = 1;
    return true;
}

// Parse fields of a deferred struct/union body `{ ... }` into env.fields[] (does NOT compute byte layout yet!)
// Exact C99-promotion zero-recursion integer constant expression evaluator for `[s, e)`:
// Uses ConstEval::ce_int_lit_ct / ce_enum_ct / ce_apply_unary / ce_apply_binary for 100% bit-exact parity!
// Handles INT, CHAR, SYM_ENUMVAL, (), unary + - ~ !, binary * / % + - << >> & ^ | (returns false on anything else).
__device__ inline bool try_eval_simple_int_expr_dev(
    const TokenStreamSoA& ts, const TuEnv& env, uint32_t s, uint32_t e, int64_t& out_val)
{
    if (s >= e || e - s > 64u) return false;
    const uint8_t*  kinds = ts.d_kind;
    const uint64_t* tvals = ts.d_val;
    const char*     src   = ts.d_src;

    // Fast path for single token `INT` / `ENUMVAL` or unary `-`/`+`/`~` `INT`
    uint8_t k0 = __ldg(kinds + s);
    if (s + 1u == e) {
        if (k0 == TK_INT || k0 == TK_CHAR) { out_val = (int64_t)__ldg(tvals + s); return true; }
        if (k0 == TK_IDENT) {
            int32_t sid = tu_find_sym_ro(env, src, env.sym_hash, __ldg(tvals + s),
                                         src + __ldg(ts.d_off + s), __ldg(ts.d_len + s));
            if (sid >= 0 && env.syms[sid].kind == SYM_ENUMVAL) { out_val = env.syms[sid].val; return true; }
        }
        return false;
    }
    if (s + 2u == e && (k0 == TK_MINUS || k0 == TK_PLUS || k0 == TK_TILDE)) {
        uint8_t k1 = __ldg(kinds + s + 1u);
        if (k1 == TK_INT || k1 == TK_CHAR) {
            uint64_t uv = __ldg(tvals + s + 1u);
            int64_t v = (int64_t)uv;
            uint8_t ct = (k1 == TK_INT) ? ConstEval::ce_int_lit_ct(uv, ts.d_flags ? __ldg(ts.d_flags + s + 1u) : 0u) : 0u;
            if (k0 == TK_MINUS) ConstEval::ce_apply_unary(31, v, ct);
            else if (k0 == TK_TILDE) ConstEval::ce_apply_unary(32, v, ct);
            out_val = v;
            return true;
        }
    }

    int64_t vstk[16] = {};
    uint8_t cstk[16] = {};
    uint8_t ostk[16] = {}; // op token kind; unary ops encoded with 0x80 bit!
    int vsp = 0, osp = 0;
    bool expect_val = true;

    auto prec_of = [](uint8_t op) -> int {
        if (op & 0x80u) return 7; // unary
        switch (op) {
            case TK_STAR: case TK_SLASH: case TK_PERCENT: return 6;
            case TK_PLUS: case TK_MINUS:                  return 5;
            case TK_SHL:  case TK_SHR:                    return 4;
            case TK_AMP:                                  return 3;
            case TK_CARET:                                return 2;
            case TK_PIPE:                                 return 1;
            default:                                      return 0;
        }
    };
    auto apply_top = [&]() -> bool {
        if (osp <= 0) return false;
        uint8_t op = ostk[--osp];
        if (op & 0x80u) {
            if (vsp < 1) return false;
            uint8_t uop = op & 0x7Fu;
            uint8_t co = (uop == TK_MINUS) ? 31 : ((uop == TK_TILDE) ? 32 : ((uop == TK_BANG) ? 33 : 30));
            ConstEval::ce_apply_unary(co, vstk[vsp - 1], cstk[vsp - 1]);
            return true;
        }
        if (vsp < 2) return false;
        int64_t b = vstk[--vsp];
        uint8_t bct = cstk[vsp];
        uint8_t bo = 0;
        switch (op) {
            case TK_STAR:    bo = 2; break;
            case TK_SLASH:   if (b == 0) return false; bo = 3; break;
            case TK_PERCENT: if (b == 0) return false; bo = 4; break;
            case TK_PLUS:    bo = 5; break;
            case TK_MINUS:   bo = 6; break;
            case TK_SHL:     if (b < 0 || b >= 64) return false; bo = 7; break;
            case TK_SHR:     if (b < 0 || b >= 64) return false; bo = 8; break;
            case TK_AMP:     bo = 15; break;
            case TK_CARET:   bo = 16; break;
            case TK_PIPE:    bo = 17; break;
            default: return false;
        }
        ConstEval::ce_apply_binary(bo, vstk[vsp - 1], cstk[vsp - 1], b, bct);
        return true;
    };

    for (uint32_t p = s; p < e; p++) {
        uint8_t k = __ldg(kinds + p);
        if (expect_val) {
            if (k == TK_INT || k == TK_CHAR) {
                if (vsp >= 16) return false;
                uint64_t uv = __ldg(tvals + p);
                vstk[vsp] = (int64_t)uv;
                cstk[vsp] = (k == TK_INT) ? ConstEval::ce_int_lit_ct(uv, ts.d_flags ? __ldg(ts.d_flags + p) : 0u) : 0u;
                vsp++;
                expect_val = false;
            } else if (k == TK_IDENT) {
                int32_t sid = tu_find_sym_ro(env, src, env.sym_hash, __ldg(tvals + p),
                                             src + __ldg(ts.d_off + p), __ldg(ts.d_len + p));
                if (sid < 0 || env.syms[sid].kind != SYM_ENUMVAL || vsp >= 16) return false;
                int64_t ev = env.syms[sid].val;
                vstk[vsp] = ev;
                cstk[vsp] = ConstEval::ce_enum_ct(ev);
                vsp++;
                expect_val = false;
            } else if (k == TK_LPAREN) {
                if (osp >= 16) return false;
                ostk[osp++] = TK_LPAREN;
            } else if (k == TK_MINUS || k == TK_PLUS || k == TK_TILDE || k == TK_BANG) {
                if (osp >= 16) return false;
                ostk[osp++] = (uint8_t)(k | 0x80u);
            } else {
                return false;
            }
        } else {
            if (k == TK_RPAREN) {
                while (osp > 0 && ostk[osp - 1] != TK_LPAREN) {
                    if (!apply_top()) return false;
                }
                if (osp == 0) return false;
                osp--; // pop '('
            } else {
                int pr = prec_of(k);
                if (pr == 0) return false;
                while (osp > 0 && ostk[osp - 1] != TK_LPAREN && prec_of(ostk[osp - 1]) >= pr) {
                    if (!apply_top()) return false;
                }
                if (osp >= 16) return false;
                ostk[osp++] = k;
                expect_val = true;
            }
        }
    }
    if (expect_val) return false;
    while (osp > 0) {
        if (ostk[osp - 1] == TK_LPAREN) return false;
        if (!apply_top()) return false;
    }
    if (vsp != 1) return false;
    out_val = vstk[0];
    return true;
}

// Out-of-line zero-recursion function-pointer struct field / typedef parser:
// Matches `(* [const|volatile|restrict] IDENT [ '[' expr ']' ]) ( [void | simple_params [, ...]] )`
// starting at `p` (`kinds[p] == TK_LPAREN`). Kept __noinline__ so `FuncParamRec fp[8]` NEVER inflates caller stack!
static __device__ __noinline__ bool try_parse_fast_fnptr_field_dev(
    const TokenStreamSoA& ts, TuEnv& env, uint32_t ret_tid,
    uint32_t& io_p, uint32_t end_p, bool ro_tags,
    uint32_t& out_ftid, uint32_t& out_nt)
{
    const uint8_t*  kinds = ts.d_kind;
    const uint64_t* tvals = ts.d_val;
    const char*     src   = ts.d_src;
    uint32_t p = io_p;
    if (p + 5u >= end_p || __ldg(kinds + p) != TK_LPAREN || __ldg(kinds + p + 1u) != TK_STAR) return false;
    p += 2u;
    while (p < end_p) {
        uint8_t qk = __ldg(kinds + p);
        if (qk == TK_CONST || qk == TK_VOLATILE || qk == TK_RESTRICT) p++;
        else break;
    }
    if (p >= end_p || __ldg(kinds + p) != TK_IDENT) return false;
    uint32_t nt = p++;
    uint32_t arr_dims[2];
    uint32_t ndims = 0u;
    while (p < end_p && __ldg(kinds + p) == TK_LBRACK) {
        if (ndims >= 2u) return false;
        uint32_t lb = p + 1u, rb = lb;
        int brd = 1;
        while (rb < end_p && brd > 0) {
            uint8_t bk = __ldg(kinds + rb);
            if (bk == TK_LBRACK) brd++;
            else if (bk == TK_RBRACK) brd--;
            if (brd > 0) rb++;
        }
        if (brd != 0 || rb <= lb) return false;
        int64_t av = 0;
        if (!try_eval_simple_int_expr_dev(ts, env, lb, rb, av) || av < 0 || av > 10000000LL) return false;
        arr_dims[ndims++] = (uint32_t)av;
        p = rb + 1u;
    }
    if (p + 2u >= end_p || __ldg(kinds + p) != TK_RPAREN || __ldg(kinds + p + 1u) != TK_LPAREN) return false;
    p += 2u; // consume ')' '('

    FuncParamRec fp[8];
    uint32_t np = 0u;
    bool variadic = false;
    if (p < end_p && __ldg(kinds + p) == TK_RPAREN) {
        p++;
    } else if (p + 1u < end_p && __ldg(kinds + p) == TK_VOID && __ldg(kinds + p + 1u) == TK_RPAREN) {
        p += 2u;
    } else {
        while (p < end_p && __ldg(kinds + p) != TK_RPAREN) {
            if (__ldg(kinds + p) == TK_ELLIPSIS) {
                variadic = true; p++;
                if (p < end_p && __ldg(kinds + p) == TK_RPAREN) { p++; break; }
                return false;
            }
            if (np >= 8u) return false;
            bool hv = false, hb = false, hc = false, hs = false, hi = false, hf = false, hd = false, hsg = false, hu = false;
            int lc = 0;
            uint32_t ctid = UINT32_MAX;
            while (p < end_p) {
                uint8_t pk = __ldg(kinds + p);
                if (pk == TK_CONST || pk == TK_VOLATILE || pk == TK_RESTRICT || pk == TK_REGISTER || pk == TK_EXTENSION) { p++; continue; }
                if (pk == TK_VOID) { hv = true; p++; continue; }
                if (pk == TK_BOOL) { hb = true; p++; continue; }
                if (pk == TK_CHAR_KW) { hc = true; p++; continue; }
                if (pk == TK_SHORT) { hs = true; p++; continue; }
                if (pk == TK_INT_KW) { hi = true; p++; continue; }
                if (pk == TK_LONG) { lc++; p++; continue; }
                if (pk == TK_FLOAT_KW || pk == TK_FLOAT32) { hf = true; p++; continue; }
                if (pk == TK_DOUBLE || pk == TK_FLOAT64 || pk == TK_FLOAT32X) { hd = true; p++; continue; }
                if (pk == TK_SIGNED) { hsg = true; p++; continue; }
                if (pk == TK_UNSIGNED) { hu = true; p++; continue; }
                if (pk == TK_BUILTIN_VA_LIST) { ctid = TID_VA_LIST; p++; continue; }
                if ((pk == TK_STRUCT || pk == TK_UNION || pk == TK_ENUM) && p + 1u < end_p && __ldg(kinds + p + 1u) == TK_IDENT) {
                    uint8_t k2 = (p + 2u < end_p) ? __ldg(kinds + p + 2u) : TK_EOF;
                    if (k2 == TK_LBRACE || k2 == TK_ATTRIBUTE || ctid != UINT32_MAX) return false;
                    uint64_t th = __ldg(tvals + p + 1u);
                    uint32_t to = __ldg(ts.d_off + p + 1u);
                    uint32_t tl = __ldg(ts.d_len + p + 1u);
                    uint32_t ttid = 0;
                    if (!tu_lookup_tag_tid(env, src, th, src + to, tl, ttid)) {
                        if (ro_tags) return false;
                        TypeRec tr{};
                        tr.kind = (pk == TK_ENUM) ? TY_ENUM : ((pk == TK_UNION) ? TY_UNION : TY_STRUCT);
                        tr.is_complete = (pk == TK_ENUM) ? 1 : 0;
                        tr.align = (pk == TK_ENUM) ? 4 : 1;
                        tr.size  = (pk == TK_ENUM) ? 4 : 0;
                        ttid = tu_alloc_type(env, tr);
                        SymRec sr{};
                        sr.name_hash = th; sr.name_off = to; sr.name_len = tl;
                        sr.type_id = ttid; sr.kind = SYM_TAG; sr.is_defined = (pk == TK_ENUM) ? 1 : 0;
                        tu_add_sym(env, env.tag_hash, sr);
                    }
                    ctid = ttid;
                    p += 2u;
                    continue;
                }
                if (pk == TK_IDENT) {
                    uint64_t ih = __ldg(tvals + p);
                    if (ih == fnv1a_cstr("__seg_gs") || ih == fnv1a_cstr("__seg_fs")) return false;
                    if (ctid == UINT32_MAX && !hv && !hb && !hc && !hs && !hi && !hf && !hd && !hsg && !hu && lc == 0) {
                        uint32_t td_tid = 0;
                        if (tu_lookup_typedef_tid(env, src, ih, src + __ldg(ts.d_off + p), __ldg(ts.d_len + p), td_tid)) {
                            ctid = td_tid;
                            p++;
                            continue;
                        }
                    }
                    break;
                }
                if (pk == TK_STAR || pk == TK_COMMA || pk == TK_RPAREN || pk == TK_LPAREN) break;
                return false;
            }
            if (ctid == UINT32_MAX && !hv && !hb && !hc && !hs && !hi && !hf && !hd && !hsg && !hu && lc == 0) return false;
            uint32_t ptid = (ctid != UINT32_MAX) ? ctid :
                            hv ? TID_VOID : hb ? TID_BOOL : hf ? TID_F32 :
                            hd ? (lc > 0 ? TID_F80 : TID_F64) :
                            hc ? ((hu || (!hsg && (env.compile_flags & CF_UNSIGNED_CHAR))) ? TID_U8 : TID_I8) :
                            hs ? (hu ? TID_U16 : TID_I16) :
                            (lc >= 1) ? (hu ? TID_U64 : TID_I64) :
                            hu ? TID_U32 : TID_I32;
            while (p < end_p && __ldg(kinds + p) == TK_STAR) {
                ptid = tu_make_ptr(env, ptid);
                p++;
                while (p < end_p) {
                    uint8_t qk = __ldg(kinds + p);
                    if (qk == TK_CONST || qk == TK_VOLATILE || qk == TK_RESTRICT) p++;
                    else break;
                }
            }
            uint32_t pnt = UINT32_MAX;
            if (p < end_p && __ldg(kinds + p) == TK_LPAREN && p + 2u < end_p && __ldg(kinds + p + 1u) == TK_STAR) {
                // Function-pointer parameter e.g. `void (*xFree)(void*)` -> decays to pointer (`TID_VOIDPTR`)!
                p += 2u;
                while (p < end_p && (__ldg(kinds + p) == TK_CONST || __ldg(kinds + p) == TK_VOLATILE || __ldg(kinds + p) == TK_RESTRICT)) p++;
                if (p < end_p && __ldg(kinds + p) == TK_IDENT) pnt = p++;
                if (p + 2u >= end_p || __ldg(kinds + p) != TK_RPAREN || __ldg(kinds + p + 1u) != TK_LPAREN) return false;
                p += 2u;
                int fpd = 1;
                while (p < end_p && fpd > 0) {
                    uint8_t fk = __ldg(kinds + p);
                    if (fk == TK_LPAREN) fpd++; else if (fk == TK_RPAREN) fpd--;
                    p++;
                }
                if (fpd != 0) return false;
                ptid = TID_VOIDPTR;
            } else {
                if (p < end_p && __ldg(kinds + p) == TK_IDENT) pnt = p++;
                if (p < end_p && __ldg(kinds + p) == TK_LBRACK) {
                    // Param array decay: `T x[]` or `T x[N]` -> `T *`
                    int brd = 1; p++;
                    while (p < end_p && brd > 0) {
                        uint8_t bk = __ldg(kinds + p);
                        if (bk == TK_LBRACK) brd++;
                        else if (bk == TK_RBRACK) brd--;
                        p++;
                    }
                    if (brd != 0) return false;
                    ptid = tu_make_ptr(env, ptid);
                }
            }
            uint8_t ek = (p < end_p) ? __ldg(kinds + p) : TK_EOF;
            if (ek != TK_COMMA && ek != TK_RPAREN) return false;
            uint8_t ptk = env.types[ptid].kind;
            if (ptk == TY_ARRAY) ptid = tu_make_ptr(env, env.types[ptid].base);
            else if (ptk == TY_FUNC) ptid = tu_make_ptr(env, ptid);
            else if (ptk == TY_VA_LIST) ptid = TID_VOIDPTR;
            FuncParamRec pr{};
            pr.type_id = ptid;
            if (pnt != UINT32_MAX) {
                pr.name_hash = __ldg(tvals + pnt);
                pr.name_off  = __ldg(ts.d_off + pnt);
                pr.name_len  = __ldg(ts.d_len + pnt);
            }
            fp[np++] = pr;
            if (ek == TK_COMMA) { p++; continue; }
            p++; // consume ')'
            break;
        }
    }

    uint32_t pstart = 0u;
    if (np > 0u) {
        pstart = env.single_threaded ? (env.num_params += np, env.num_params - np)
                                     : atomicAdd(&env.num_params, np);
        for (uint32_t k = 0u; k < np; k++) {
            if (pstart + k < env.max_params) env.params[pstart + k] = fp[k];
        }
    }
    uint32_t stored_np = (np > 0u && pstart < env.max_params)
        ? ((pstart + np <= env.max_params) ? np : (env.max_params - pstart)) : 0u;
    TypeRec ftr{};
    ftr.kind = TY_FUNC; ftr.is_complete = 1; ftr.size = 8; ftr.align = 8;
    ftr.base = ret_tid;
    ftr.members_start = (stored_np > 0u) ? pstart : 0u;
    ftr.members_count = stored_np;
    ftr.is_variadic = variadic ? 1 : 0;
    uint32_t fn_tid = tu_alloc_type(env, ftr);
    uint32_t ptr_tid = tu_make_ptr(env, fn_tid);
    for (int d = (int)ndims - 1; d >= 0; d--) {
        ptr_tid = tu_make_array(env, ptr_tid, arr_dims[d], true);
    }
    io_p = p;
    out_ftid = ptr_tid;
    out_nt = nt;
    return true;
}

static __device__ __noinline__ void parse_struct_body_fields_dev(
    const TokenStreamSoA& ts, const DeferredStructDef& def, TuEnv& env, DeclScratchHdr* ds)
{
    TokCursor cur{&ts, def.lbrace + 1u, def.rbrace + 1u, ds};
    uint32_t fmark = ds ? ds->field_sp : 0;
    uint32_t fcap_tot = ds ? (ds->field_cap ? ds->field_cap : (ds->is_hdr_only ? 0u : 2048u)) : 0u;
    uint32_t fcap  = (ds && fmark < fcap_tot) ? (fcap_tot - fmark) : 0u;
    uint32_t max_lf = (fcap < 256u) ? fcap : 256u;
    FieldRec* fbase_ptr = ds ? (ds->fbuf ? ds->fbuf : (ds->is_hdr_only ? nullptr : ((DeclScratch*)ds)->field_stack)) : nullptr;
    FieldRec* lfields = fbase_ptr ? (fbase_ptr + fmark) : nullptr;
    int nf = 0;
    if (ds) ds->field_sp = fmark + max_lf;

    while (cur.pos < def.rbrace && cur.kind() != TK_RBRACE) {
        uint32_t f_before = cur.pos;
        if (cur.match(TK_SEMI)) continue;
        if (try_parse_pragma_pack(cur, env)) continue;
        if (cur.kind() == TK_STATIC_ASSERT) {
            cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN); cur.match(TK_SEMI); continue;
        }
        // Inline 85% fast-path for simple struct fields!
        {
            const uint8_t* kinds = cur.kinds;
            uint32_t p = cur.pos, end_p = def.rbrace;
            bool hv = false, hb = false, hc = false, hs = false, hi = false, hf = false, hd = false, hsg = false, hu = false;
            int lc = 0;
            uint32_t ctid = UINT32_MAX;
            bool ok = true;
            while (p < end_p) {
                uint8_t pk = __ldg(kinds + p);
                if (pk == TK_CONST || pk == TK_VOLATILE || pk == TK_RESTRICT) { p++; continue; }
                if (pk == TK_VOID) { hv = true; p++; continue; }
                if (pk == TK_BOOL) { hb = true; p++; continue; }
                if (pk == TK_CHAR_KW) { hc = true; p++; continue; }
                if (pk == TK_SHORT) { hs = true; p++; continue; }
                if (pk == TK_INT_KW) { hi = true; p++; continue; }
                if (pk == TK_LONG) { lc++; p++; continue; }
                if (pk == TK_FLOAT_KW) { hf = true; p++; continue; }
                if (pk == TK_DOUBLE) { hd = true; p++; continue; }
                if (pk == TK_SIGNED) { hsg = true; p++; continue; }
                if (pk == TK_UNSIGNED) { hu = true; p++; continue; }
                if ((pk == TK_STRUCT || pk == TK_UNION || pk == TK_ENUM) && p + 1 < end_p && __ldg(kinds + p + 1) == TK_IDENT) {
                    uint8_t k2 = (p + 2 < end_p) ? __ldg(kinds + p + 2) : TK_EOF;
                    if (k2 != TK_LBRACE && k2 != TK_ATTRIBUTE && ctid == UINT32_MAX) {
                        uint64_t th = __ldg(cur.vals + p + 1);
                        uint32_t to = __ldg(cur.offs + p + 1);
                        uint32_t tl = __ldg(cur.lens + p + 1);
                        uint32_t ttid = 0;
                        if (!tu_lookup_tag_tid(env, cur.src, th, cur.src + to, tl, ttid)) {
                            TypeRec tr{};
                            tr.kind = (pk == TK_ENUM) ? TY_ENUM : ((pk == TK_UNION) ? TY_UNION : TY_STRUCT);
                            tr.is_complete = (pk == TK_ENUM) ? 1 : 0;
                            tr.align = (pk == TK_ENUM) ? 4 : 1;
                            tr.size  = (pk == TK_ENUM) ? 4 : 0;
                            ttid = tu_alloc_type(env, tr);
                            SymRec sr{};
                            sr.name_hash = th; sr.name_off = to; sr.name_len = tl;
                            sr.type_id = ttid; sr.kind = SYM_TAG; sr.is_defined = (pk == TK_ENUM) ? 1 : 0;
                            tu_add_sym(env, env.tag_hash, sr);
                        }
                        ctid = ttid;
                        p += 2;
                        continue;
                    }
                    ok = false; break;
                }
                if (pk == TK_IDENT) {
                    uint64_t ih = __ldg(cur.vals + p);
                    if (ih == fnv1a_cstr("__seg_gs") || ih == fnv1a_cstr("__seg_fs")) { ok = false; break; }
                    if (ctid == UINT32_MAX && !hv && !hb && !hc && !hs && !hi && !hf && !hd && !hsg && !hu && lc == 0) {
                        uint32_t td_tid = 0;
                        if (tu_lookup_typedef_tid(env, cur.src, ih, cur.src + __ldg(cur.offs + p), __ldg(cur.lens + p), td_tid)) {
                            ctid = td_tid;
                            p++;
                            continue;
                        }
                    }
                    break;
                }
                if (pk == TK_STAR || pk == TK_LPAREN) break;
                ok = false; break;
            }
            if (ok && (ctid != UINT32_MAX || hv || hb || hc || hs || hi || hf || hd || hsg || hu || lc > 0)) {
                uint32_t btid = (ctid != UINT32_MAX) ? ctid :
                                hv ? TID_VOID : hb ? TID_BOOL : hf ? TID_F32 :
                                hd ? (lc > 0 ? TID_F80 : TID_F64) :
                                hc ? ((hu || (!hsg && (env.compile_flags & CF_UNSIGNED_CHAR))) ? TID_U8 : TID_I8) :
                                hs ? (hu ? TID_U16 : TID_I16) :
                                (lc >= 1) ? (hu ? TID_U64 : TID_I64) :
                                hu ? TID_U32 : TID_I32;
                uint32_t qtid = btid;
                while (p < end_p && __ldg(kinds + p) == TK_STAR) {
                    qtid = tu_make_ptr(env, qtid);
                    p++;
                    while (p < end_p) {
                        uint8_t qk = __ldg(kinds + p);
                        if (qk == TK_CONST || qk == TK_VOLATILE || qk == TK_RESTRICT) p++;
                        else break;
                    }
                }
                if (p < end_p && __ldg(kinds + p) == TK_IDENT) {
                    uint32_t nt = p++;
                    uint8_t nk = (p < end_p) ? __ldg(kinds + p) : TK_EOF;
                    if (nk == TK_SEMI) {
                        if ((uint32_t)nf < max_lf && lfields) {
                            FieldRec f{};
                            f.type_id   = qtid;
                            f.name_hash = __ldg(cur.vals + nt);
                            f.name_off  = __ldg(cur.offs + nt);
                            f.name_len  = __ldg(cur.lens + nt);
                            lfields[nf++] = f;
                        }
                        cur.pos = p + 1;
                        continue;
                    }
                    if (nk == TK_LBRACK && p + 3 < end_p &&
                        __ldg(kinds + p + 1) == TK_INT && __ldg(kinds + p + 2) == TK_RBRACK &&
                        __ldg(kinds + p + 3) == TK_SEMI) {
                        uint32_t alen = (uint32_t)__ldg(cur.vals + p + 1);
                        uint32_t atid = tu_make_array(env, qtid, alen, true);
                        if ((uint32_t)nf < max_lf && lfields) {
                            FieldRec f{};
                            f.type_id   = atid;
                            f.name_hash = __ldg(cur.vals + nt);
                            f.name_off  = __ldg(cur.offs + nt);
                            f.name_len  = __ldg(cur.lens + nt);
                            lfields[nf++] = f;
                        }
                        cur.pos = p + 4;
                        continue;
                    }
                } else if (p < end_p && __ldg(kinds + p) == TK_LPAREN) {
                    uint32_t fp_p = p;
                    uint32_t fntid = 0, fnnt = UINT32_MAX;
                    if (try_parse_fast_fnptr_field_dev(ts, env, qtid, fp_p, end_p, false, fntid, fnnt) &&
                        fp_p < end_p && __ldg(kinds + fp_p) == TK_SEMI) {
                        if ((uint32_t)nf < max_lf && lfields) {
                            FieldRec f{};
                            f.type_id   = fntid;
                            f.name_hash = __ldg(cur.vals + fnnt);
                            f.name_off  = __ldg(cur.offs + fnnt);
                            f.name_len  = __ldg(cur.lens + fnnt);
                            lfields[nf++] = f;
                        }
                        cur.pos = fp_p + 1u;
                        continue;
                    }
                }
            }
        }
        uint16_t ff = 0, fa = 0;
        uint32_t base_tid = parse_type_specifiers(cur, env, ff, fa, 2);
        if (cur.match(TK_SEMI)) {
            if ((env.types[base_tid].kind == TY_STRUCT || env.types[base_tid].kind == TY_UNION) && (uint32_t)nf < max_lf && lfields) {
                FieldRec f{}; f.type_id = base_tid; f.is_anon = 1;
                f.offset = fa; f.pad = (ff & SF_PACKED) ? 1 : 0;
                lfields[nf++] = f;
            }
            continue;
        }
        while (cur.pos < def.rbrace && cur.kind() != TK_SEMI && cur.kind() != TK_RBRACE) {
            uint32_t d_before = cur.pos;
            uint32_t name_tok = UINT32_MAX;
            uint16_t dff = ff, dfa = fa;
            uint32_t ftid = base_tid;
            if (cur.kind() != TK_COLON) {
                ftid = parse_declarator(cur, env, base_tid, name_tok, true, 2, nullptr, &dff, &dfa);
            }
            uint8_t bw = 0;
            bool is_bf = false;
            if (cur.match(TK_COLON)) {
                is_bf = true;
                int64_t w = parse_const_expr(cur, env, 2);
                if (w < 0) w = 0;
                if (w > 64) w = 64;
                bw = (uint8_t)w;
            }
            uint8_t ak = cur.kind();
            if (ak == TK_ATTRIBUTE || ak == TK_EXTENSION || ak == TK_NORETURN || ak == TK_THREAD || ak == TK_ALIGNAS || ak == TK_ASM) {
                skip_gnu_attrs(cur, env, dff, dfa);
            }
            if ((uint32_t)nf < max_lf && lfields) {
                FieldRec f{};
                f.type_id = ftid;
                f.bit_width = is_bf ? (bw == 0 ? 255 : bw) : 0;
                f.offset = dfa; f.pad = (dff & SF_PACKED) ? 1 : 0;
                if (name_tok != UINT32_MAX) {
                    f.name_hash = __ldg(cur.vals + name_tok);
                    f.name_off  = __ldg(cur.offs + name_tok);
                    f.name_len  = __ldg(cur.lens + name_tok);
                } else if (!is_bf && (env.types[ftid].kind == TY_STRUCT || env.types[ftid].kind == TY_UNION)) {
                    f.is_anon = 1;
                }
                lfields[nf++] = f;
            }
            if (!cur.match(TK_COMMA)) break;
            if (cur.pos == d_before) break;
        }
        cur.match(TK_SEMI);
        if (cur.pos == f_before) cur.pos++;
    }

    uint32_t fstart = env.single_threaded ? (env.num_fields += (uint32_t)nf, env.num_fields - (uint32_t)nf)
                                          : atomicAdd(&env.num_fields, (uint32_t)nf);
    for (int i = 0; i < nf; i++) {
        if (fstart + (uint32_t)i < env.max_fields) env.fields[fstart + (uint32_t)i] = lfields[i];
    }
    uint32_t stored_nf = (fstart < env.max_fields) ? ((fstart + (uint32_t)nf <= env.max_fields) ? (uint32_t)nf : (env.max_fields - fstart)) : 0;
    TypeRec& st = env.types[def.tid];
    st.members_start = (stored_nf > 0) ? fstart : 0;
    st.members_count = stored_nf;
    if (ds) ds->field_sp = fmark;
}

static __device__ __noinline__ void ensure_type_complete(
    TuEnv& env, const TokenStreamSoA* ts, uint32_t tid, void* dscr, int depth)
{
    if (depth > 16 || tid >= env.max_types) return;
    TypeRec& t = env.types[tid];
    if (t.kind == TY_ARRAY) {
        ensure_type_complete(env, ts, t.base, dscr, depth + 1);
        const TypeRec& et = env.types[t.base];
        t.align = et.align ? et.align : 1;
        if (t.is_complete) t.size = et.size * t.array_len;
        return;
    }
    if ((t.kind == TY_STRUCT || t.kind == TY_UNION) && !t.is_complete && t.base > 0 && dscr && ts) {
        DeclScratchHdr* ds = (DeclScratchHdr*)dscr;
        if (!ds->deferred_structs) return;
        DeferredStructDef& def = ds->deferred_structs[t.base - 1u];
        if (def.done) return;
        def.done = 1;
        def.parsed = 1;
        t.base = 0;
        parse_struct_body_fields_dev(*ts, def, env, ds);
        for (uint32_t i = 0; i < t.members_count && t.members_start + i < env.max_fields; i++) {
            uint32_t ftid = env.fields[t.members_start + i].type_id;
            if (ftid < env.max_types) {
                uint8_t fk = env.types[ftid].kind;
                if (fk == TY_STRUCT || fk == TY_UNION || fk == TY_ARRAY) {
                    ensure_type_complete(env, ts, ftid, dscr, depth + 1);
                }
            }
        }
        layout_struct_fields_dev(env, tid, def.is_union != 0, (def.sflags & SF_PACKED) != 0, def.salign, true, def.pack_align);
    }
}

__device__ __forceinline__ bool is_builtin_sizeof_at(const uint8_t* kinds, uint32_t p, uint32_t lim) {
    if (p + 3u >= lim || __ldg(kinds + p + 1u) != TK_LPAREN) return false;
    bool has_b = false;
    uint32_t qlim = (p + 12u < lim) ? (p + 12u) : lim;
    for (uint32_t q = p + 2u; q < qlim; q++) {
        uint8_t k = __ldg(kinds + q);
        if (k == TK_RPAREN) return has_b;
        if (k == TK_VOID || k == TK_BOOL || k == TK_CHAR_KW || k == TK_SHORT || k == TK_INT_KW ||
            k == TK_LONG || k == TK_FLOAT_KW || k == TK_DOUBLE || k == TK_INT128 || k == TK_SIGNED || k == TK_UNSIGNED) {
            has_b = true; continue;
        }
        if (k == TK_CONST || k == TK_VOLATILE || k == TK_RESTRICT || k == TK_STAR) continue;
        return false;
    }
    return false;
}

static __device__ __noinline__ uint32_t parse_struct_or_union(TokCursor& cur, TuEnv& env, bool is_union, uint16_t outer_flags, int depth) {
    cur.pos++; // consume 'struct' or 'union'
    uint16_t sflags = outer_flags, salign = 0;
    {
        uint8_t ak = cur.kind();
        if (ak == TK_ATTRIBUTE || ak == TK_EXTENSION || ak == TK_NORETURN || ak == TK_THREAD || ak == TK_ALIGNAS || ak == TK_ASM) {
            skip_gnu_attrs(cur, env, sflags, salign);
        }
    }

    uint32_t tid = 0;
    if (cur.kind() == TK_IDENT) {
        uint64_t h = cur.tok_val();
        uint32_t off = cur.tok_off(), len = cur.tok_len();
        cur.pos++;
        if (!tu_lookup_tag_tid(env, cur.src, h, cur.src + off, len, tid)) {
            TypeRec tr{};
            tr.kind = is_union ? TY_UNION : TY_STRUCT;
            tr.is_complete = 0; tr.align = 1; tr.size = 0;
            tid = tu_alloc_type(env, tr);
            SymRec sr{};
            sr.name_hash = h; sr.name_off = off; sr.name_len = len;
            sr.type_id = tid; sr.kind = SYM_TAG; sr.is_defined = 0;
            tu_add_sym(env, env.tag_hash, sr);
        }
    } else {
        TypeRec tr{};
        tr.kind = is_union ? TY_UNION : TY_STRUCT;
        tr.is_complete = 0; tr.align = 1; tr.size = 0;
        tid = tu_alloc_type(env, tr);
    }

    if (cur.kind() != TK_LBRACE) return tid;

    // Defer top-level struct/union definitions (including anonymous nested structs/unions & builtin sizeof!) to parallel Phase 3B-Struct!
    DeclScratchHdr* ds = (DeclScratchHdr*)cur.dscr;
    if (depth <= 1 && env.single_threaded && ds && ds->deferred_structs && ds->deferred_struct_cnt &&
        !env.types[tid].is_complete && env.types[tid].base == 0) {
        uint32_t lb = cur.pos;
        uint32_t rb = (cur.ts->d_match && cur.ts->d_match[lb] != UINT32_MAX && cur.ts->d_match[lb] < cur.end)
                      ? cur.ts->d_match[lb] : UINT32_MAX;
        if (rb != UINT32_MAX && rb > lb + 4u && rb - lb <= 16384u) {
            bool defer_ok = true;
            const uint8_t* kinds = cur.kinds;
            for (uint32_t p = lb + 1u; p < rb; p++) {
                uint8_t k = __ldg(kinds + p);
                if (k == TK_BUILTIN_OFFSETOF || k == TK_TYPEOF || k == TK_HASH) {
                    defer_ok = false; break;
                }
                if (k == TK_ENUM) {
                    uint8_t k1 = (p + 1u < rb) ? __ldg(kinds + p + 1u) : TK_EOF;
                    uint8_t k2 = (p + 2u < rb) ? __ldg(kinds + p + 2u) : TK_EOF;
                    if (!(k1 == TK_IDENT && (k2 == TK_IDENT || k2 == TK_STAR || k2 == TK_CONST || k2 == TK_VOLATILE))) {
                        defer_ok = false; break;
                    }
                }
                if ((k == TK_SIZEOF || k == TK_ALIGNOF) && !is_builtin_sizeof_at(kinds, p, rb)) {
                    defer_ok = false; break;
                }
                if ((k == TK_STRUCT || k == TK_UNION) && p + 2u < rb &&
                    __ldg(kinds + p + 1u) == TK_IDENT && __ldg(kinds + p + 2u) == TK_LBRACE) {
                    defer_ok = false; break; // named inner struct defines a file-scope tag
                }
            }
            if (defer_ok) {
                uint32_t ds_idx = atomicAdd(ds->deferred_struct_cnt, 1u);
                if (ds_idx < ds->max_deferred_structs) {
                    cur.pos = rb + 1u;
                    uint8_t ak = cur.kind();
                    if (ak == TK_ATTRIBUTE || ak == TK_EXTENSION || ak == TK_NORETURN || ak == TK_THREAD || ak == TK_ALIGNAS || ak == TK_ASM) {
                        skip_gnu_attrs(cur, env, sflags, salign);
                    }
                    ds->deferred_structs[ds_idx] = {
                        ds->cur_tu_id, tid, lb, rb, sflags, salign,
                        is_union ? (uint8_t)1 : (uint8_t)0, 0, 0, env.pack_align
                    };
                    env.types[tid].base = ds_idx + 1u;
                    return tid;
                }
            }
        }
    }

    cur.pos++; // consume '{'

    // Collect fields in per-worker VRAM scratchpad (zero 8KB stack array!)
    // Adaptive slice sizes support 25+ nested anonymous structs/unions (e.g. Linux `struct slab`) while keeping 256 top-level fields!
    uint32_t fmark = ds ? ds->field_sp : 0;
    uint32_t fcap_tot = ds ? (ds->field_cap ? ds->field_cap : (ds->is_hdr_only ? 0u : 2048u)) : 0u;
    uint32_t fcap  = (ds && fmark < fcap_tot) ? (fcap_tot - fmark) : 0u;
    uint32_t want  = (depth <= 1) ? 256u : ((depth <= 3) ? 128u : 64u);
    uint32_t max_lf = (fcap < want) ? fcap : want;
    FieldRec* fbase_ptr = ds ? (ds->fbuf ? ds->fbuf : (ds->is_hdr_only ? nullptr : ((DeclScratch*)ds)->field_stack)) : nullptr;
    FieldRec* lfields = fbase_ptr ? (fbase_ptr + fmark) : nullptr;
    int nf = 0;
    if (ds) ds->field_sp = fmark + max_lf; // reserve slice across nested struct parses!

    while (cur.pos < cur.end && cur.kind() != TK_RBRACE) {
        uint32_t f_before = cur.pos;
        if (cur.match(TK_SEMI)) continue;
        if (try_parse_pragma_pack(cur, env)) continue;
        if (cur.kind() == TK_STATIC_ASSERT) {
            cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN); cur.match(TK_SEMI); continue;
        }
        // Inline 85% fast-path for simple struct fields (`[const|volatile] <builtin|typedef|struct tag> [*] IDENT ([INT])? ;`)
        // Eliminates BOTH __noinline__ parse_type_specifiers AND __noinline__ parse_declarator on 85% of all struct fields!
        {
            const uint8_t* kinds = cur.kinds;
            uint32_t p = cur.pos, end_p = cur.end;
            bool hv = false, hb = false, hc = false, hs = false, hi = false, hf = false, hd = false, hsg = false, hu = false;
            int lc = 0;
            uint32_t ctid = UINT32_MAX;
            bool ok = true;
            while (p < end_p) {
                uint8_t pk = __ldg(kinds + p);
                if (pk == TK_CONST || pk == TK_VOLATILE || pk == TK_RESTRICT) { p++; continue; }
                if (pk == TK_VOID) { hv = true; p++; continue; }
                if (pk == TK_BOOL) { hb = true; p++; continue; }
                if (pk == TK_CHAR_KW) { hc = true; p++; continue; }
                if (pk == TK_SHORT) { hs = true; p++; continue; }
                if (pk == TK_INT_KW) { hi = true; p++; continue; }
                if (pk == TK_LONG) { lc++; p++; continue; }
                if (pk == TK_FLOAT_KW) { hf = true; p++; continue; }
                if (pk == TK_DOUBLE) { hd = true; p++; continue; }
                if (pk == TK_SIGNED) { hsg = true; p++; continue; }
                if (pk == TK_UNSIGNED) { hu = true; p++; continue; }
                if ((pk == TK_STRUCT || pk == TK_UNION || pk == TK_ENUM) && p + 1 < end_p && __ldg(kinds + p + 1) == TK_IDENT) {
                    uint8_t k2 = (p + 2 < end_p) ? __ldg(kinds + p + 2) : TK_EOF;
                    if (k2 != TK_LBRACE && k2 != TK_ATTRIBUTE && ctid == UINT32_MAX) {
                        uint64_t th = __ldg(cur.vals + p + 1);
                        uint32_t to = __ldg(cur.offs + p + 1);
                        uint32_t tl = __ldg(cur.lens + p + 1);
                        uint32_t ttid = 0;
                        if (!tu_lookup_tag_tid(env, cur.src, th, cur.src + to, tl, ttid)) {
                            TypeRec tr{};
                            tr.kind = (pk == TK_ENUM) ? TY_ENUM : ((pk == TK_UNION) ? TY_UNION : TY_STRUCT);
                            tr.is_complete = (pk == TK_ENUM) ? 1 : 0;
                            tr.align = (pk == TK_ENUM) ? 4 : 1;
                            tr.size  = (pk == TK_ENUM) ? 4 : 0;
                            ttid = tu_alloc_type(env, tr);
                            SymRec sr{};
                            sr.name_hash = th; sr.name_off = to; sr.name_len = tl;
                            sr.type_id = ttid; sr.kind = SYM_TAG; sr.is_defined = (pk == TK_ENUM) ? 1 : 0;
                            tu_add_sym(env, env.tag_hash, sr);
                        }
                        ctid = ttid;
                        p += 2;
                        continue;
                    }
                    ok = false; break;
                }
                if (pk == TK_IDENT) {
                    uint64_t ih = __ldg(cur.vals + p);
                    if (ih == fnv1a_cstr("__seg_gs") || ih == fnv1a_cstr("__seg_fs")) { ok = false; break; }
                    if (ctid == UINT32_MAX && !hv && !hb && !hc && !hs && !hi && !hf && !hd && !hsg && !hu && lc == 0) {
                        uint32_t td_tid = 0;
                        if (tu_lookup_typedef_tid(env, cur.src, ih, cur.src + __ldg(cur.offs + p), __ldg(cur.lens + p), td_tid)) {
                            ctid = td_tid;
                            p++;
                            continue;
                        }
                    }
                    break;
                }
                if (pk == TK_STAR || pk == TK_LPAREN) break;
                ok = false; break;
            }
            if (ok && (ctid != UINT32_MAX || hv || hb || hc || hs || hi || hf || hd || hsg || hu || lc > 0)) {
                uint32_t btid = (ctid != UINT32_MAX) ? ctid :
                                hv ? TID_VOID : hb ? TID_BOOL : hf ? TID_F32 :
                                hd ? (lc > 0 ? TID_F80 : TID_F64) :
                                hc ? ((hu || (!hsg && (env.compile_flags & CF_UNSIGNED_CHAR))) ? TID_U8 : TID_I8) :
                                hs ? (hu ? TID_U16 : TID_I16) :
                                (lc >= 1) ? (hu ? TID_U64 : TID_I64) :
                                hu ? TID_U32 : TID_I32;
                uint32_t qtid = btid;
                while (p < end_p && __ldg(kinds + p) == TK_STAR) {
                    qtid = tu_make_ptr(env, qtid);
                    p++;
                    while (p < end_p) {
                        uint8_t qk = __ldg(kinds + p);
                        if (qk == TK_CONST || qk == TK_VOLATILE || qk == TK_RESTRICT) p++;
                        else break;
                    }
                }
                if (p < end_p && __ldg(kinds + p) == TK_IDENT) {
                    uint32_t nt = p++;
                    uint8_t nk = (p < end_p) ? __ldg(kinds + p) : TK_EOF;
                    if (nk == TK_SEMI) {
                        if ((uint32_t)nf < max_lf && lfields) {
                            FieldRec f{};
                            f.type_id   = qtid;
                            f.name_hash = __ldg(cur.vals + nt);
                            f.name_off  = __ldg(cur.offs + nt);
                            f.name_len  = __ldg(cur.lens + nt);
                            lfields[nf++] = f;
                        }
                        cur.pos = p + 1;
                        continue;
                    }
                    if (nk == TK_LBRACK && p + 3 < end_p &&
                        __ldg(kinds + p + 1) == TK_INT && __ldg(kinds + p + 2) == TK_RBRACK &&
                        __ldg(kinds + p + 3) == TK_SEMI) {
                        uint32_t alen = (uint32_t)__ldg(cur.vals + p + 1);
                        uint32_t atid = tu_make_array(env, qtid, alen, true);
                        if ((uint32_t)nf < max_lf && lfields) {
                            FieldRec f{};
                            f.type_id   = atid;
                            f.name_hash = __ldg(cur.vals + nt);
                            f.name_off  = __ldg(cur.offs + nt);
                            f.name_len  = __ldg(cur.lens + nt);
                            lfields[nf++] = f;
                        }
                        cur.pos = p + 4;
                        continue;
                    }
                } else if (p < end_p && __ldg(kinds + p) == TK_LPAREN) {
                    uint32_t fp_p = p;
                    uint32_t fntid = 0, fnnt = UINT32_MAX;
                    if (try_parse_fast_fnptr_field_dev(*cur.ts, env, qtid, fp_p, end_p, false, fntid, fnnt) &&
                        fp_p < end_p && __ldg(kinds + fp_p) == TK_SEMI) {
                        if ((uint32_t)nf < max_lf && lfields) {
                            FieldRec f{};
                            f.type_id   = fntid;
                            f.name_hash = __ldg(cur.vals + fnnt);
                            f.name_off  = __ldg(cur.offs + fnnt);
                            f.name_len  = __ldg(cur.lens + fnnt);
                            lfields[nf++] = f;
                        }
                        cur.pos = fp_p + 1u;
                        continue;
                    }
                }
            }
        }
        uint16_t ff = 0, fa = 0;
        uint32_t base_tid = parse_type_specifiers(cur, env, ff, fa, depth + 1);
        if (cur.match(TK_SEMI)) {
            // Anonymous struct/union member!
            if ((env.types[base_tid].kind == TY_STRUCT || env.types[base_tid].kind == TY_UNION) && (uint32_t)nf < max_lf && lfields) {
                FieldRec f{};
                f.type_id = base_tid; f.is_anon = 1;
                f.offset = fa; f.pad = (ff & SF_PACKED) ? 1 : 0; // stash per-field align/packed until layout!
                lfields[nf++] = f;
            }
            continue;
        }
        while (cur.pos < cur.end && cur.kind() != TK_SEMI && cur.kind() != TK_RBRACE) {
            uint32_t d_before = cur.pos;
            uint32_t name_tok = UINT32_MAX;
            uint16_t dff = ff, dfa = fa;
            uint32_t ftid = base_tid;
            // Inline fast-path for simple struct fields (`[*] IDENT ;` or `[*] IDENT ,`) — skips __noinline__ parse_declarator!
            {
                uint32_t p = cur.pos, end_p = cur.end;
                const uint8_t* kinds = cur.kinds;
                uint32_t qtid = base_tid;
                bool fast_ok = false;
                while (p < end_p && __ldg(kinds + p) == TK_STAR) {
                    qtid = tu_make_ptr(env, qtid);
                    p++;
                    while (p < end_p) {
                        uint8_t pk = __ldg(kinds + p);
                        if (pk == TK_CONST || pk == TK_VOLATILE || pk == TK_RESTRICT) p++;
                        else break;
                    }
                }
                if (p < end_p && __ldg(kinds + p) == TK_IDENT) {
                    uint8_t nk = (p + 1 < end_p) ? __ldg(kinds + p + 1) : TK_EOF;
                    if (nk == TK_SEMI || nk == TK_COMMA) {
                        ftid = qtid;
                        name_tok = p;
                        cur.pos = p + 1;
                        fast_ok = true;
                        if ((uint32_t)nf < max_lf && lfields) {
                            FieldRec f{};
                            f.type_id   = ftid;
                            f.offset    = dfa; f.pad = (dff & SF_PACKED) ? 1 : 0;
                            f.name_hash = __ldg(cur.vals + name_tok);
                            f.name_off  = __ldg(cur.offs + name_tok);
                            f.name_len  = __ldg(cur.lens + name_tok);
                            lfields[nf++] = f;
                        }
                        if (nk == TK_COMMA) { cur.pos++; continue; }
                        break;
                    }
                }
                if (fast_ok) break;
            }
            if (cur.kind() != TK_COLON) {
                ftid = parse_declarator(cur, env, base_tid, name_tok, true, depth + 1, nullptr, &dff, &dfa);
            }
            uint8_t bw = 0;
            bool is_bf = false;
            if (cur.match(TK_COLON)) {
                is_bf = true;
                int64_t w = parse_const_expr(cur, env, depth + 1);
                if (w < 0) w = 0;
                if (w > 64) w = 64;
                bw = (uint8_t)w;
            }
            skip_gnu_attrs(cur, env, dff, dfa);
            if ((uint32_t)nf < max_lf && lfields) {
                FieldRec f{};
                f.type_id = ftid;
                f.bit_width = is_bf ? (bw == 0 ? 255 : bw) : 0; // 255 marks zero-width bitfield :0!
                f.offset = dfa; f.pad = (dff & SF_PACKED) ? 1 : 0; // stash per-field align/packed until layout!
                if (name_tok != UINT32_MAX) {
                    f.name_hash = cur.ts->d_val[name_tok];
                    f.name_off  = cur.ts->d_off[name_tok];
                    f.name_len  = cur.ts->d_len[name_tok];
                } else if (!is_bf && (env.types[ftid].kind == TY_STRUCT || env.types[ftid].kind == TY_UNION)) {
                    f.is_anon = 1;
                }
                lfields[nf++] = f;
            }
            if (!cur.match(TK_COMMA)) break;
            if (cur.pos == d_before) break;
        }
        cur.match(TK_SEMI);
        if (cur.pos == f_before) cur.pos++; // progress guarantee!
    }
    cur.match(TK_RBRACE);
    {
        uint8_t ak = cur.kind();
        if (ak == TK_ATTRIBUTE || ak == TK_EXTENSION || ak == TK_NORETURN || ak == TK_THREAD || ak == TK_ALIGNAS || ak == TK_ASM) {
            skip_gnu_attrs(cur, env, sflags, salign);
        }
    }

    bool packed = (sflags & SF_PACKED) != 0;

    // Layout struct/union fields per System V AMD64 ABI (including bitfields!)
    uint32_t fstart = env.single_threaded ? (env.num_fields += (uint32_t)nf, env.num_fields - (uint32_t)nf)
                                          : atomicAdd(&env.num_fields, (uint32_t)nf);
    for (int i = 0; i < nf; i++) {
        if (env.single_threaded) {
            uint32_t ftid = lfields[i].type_id;
            if (ftid < env.max_types) {
                const TypeRec& ft0 = env.types[ftid];
                if ((!ft0.is_complete && (ft0.kind == TY_STRUCT || ft0.kind == TY_UNION) && ft0.base > 0) ||
                    ft0.kind == TY_ARRAY) {
                    ensure_type_complete(env, cur.ts, ftid, cur.dscr, 0);
                }
            }
        }
        if (fstart + (uint32_t)i < env.max_fields) env.fields[fstart + (uint32_t)i] = lfields[i];
    }
    uint32_t stored_nf = (fstart < env.max_fields) ? ((fstart + (uint32_t)nf <= env.max_fields) ? (uint32_t)nf : (env.max_fields - fstart)) : 0;
    TypeRec& st = env.types[tid];
    st.members_start = (stored_nf > 0) ? fstart : 0;
    st.members_count = stored_nf;
    if (env.single_threaded) {
        layout_struct_fields_dev(env, tid, is_union, packed, salign, true, env.pack_align);
    } else {
        if (!layout_struct_fields_dev(env, tid, is_union, packed, salign, false, env.pack_align)) {
            if (ds && ds->deferred_structs && ds->deferred_struct_cnt) {
                uint32_t ds_idx = atomicAdd(ds->deferred_struct_cnt, 1u);
                if (ds_idx < ds->max_deferred_structs) {
                    ds->deferred_structs[ds_idx] = {
                        ds->cur_tu_id, tid, 0, 0, sflags, salign,
                        is_union ? (uint8_t)1 : (uint8_t)0, 0, 1, env.pack_align
                    };
                    st.base = ds_idx + 1u;
                } else {
                    layout_struct_fields_dev(env, tid, is_union, packed, salign, true, env.pack_align);
                }
            } else {
                layout_struct_fields_dev(env, tid, is_union, packed, salign, true, env.pack_align);
            }
        }
    }
    if (ds) ds->field_sp = fmark;
    return tid;
}

// ============================================================
// Declaration Specifiers Parser
// ============================================================
static __device__ __noinline__ uint32_t parse_type_specifiers(
    TokCursor& cur, TuEnv& env, uint16_t& out_flags, uint16_t& out_align, int depth,
    const LocalTypedefTable* ltabs, DeclAttrInfo* attr)
{
    uint16_t fl = 0, al = 0;
    bool has_void = false, has_bool = false, has_char = false, has_short = false;
    bool has_int = false, has_float = false, has_double = false;
    bool has_signed = false, has_unsigned = false, has_int128 = false;
    int  long_cnt = 0;
    uint32_t custom_tid = UINT32_MAX;

    const uint8_t* kinds = cur.kinds;
    uint32_t pos = cur.pos;
    uint32_t end = cur.end;

    while (pos < end) {
        uint8_t k = __ldg(kinds + pos);
        switch (k) {
            case TK_EXTENSION: case TK_NORETURN: case TK_THREAD:
                pos++; continue;
            case TK_ATTRIBUTE: case TK_ALIGNAS: case TK_ASM:
                cur.pos = pos;
                skip_gnu_attrs(cur, env, fl, al, nullptr, nullptr, attr);
                pos = cur.pos;
                continue;
            case TK_TYPEDEF:  fl |= SF_TYPEDEF; pos++; continue;
            case TK_EXTERN:   fl |= SF_EXTERN;  pos++; continue;
            case TK_STATIC:   fl |= SF_STATIC;  pos++; continue;
            case TK_INLINE:   fl |= SF_INLINE;  pos++; continue;
            case TK_REGISTER: fl |= SF_REGISTER; pos++; continue;
            case TK_CONST:    fl |= SF_CONST;   pos++; continue;
            case TK_VOLATILE: fl |= SF_VOLATILE; pos++; continue;
            case TK_AUTO: case TK_RESTRICT: case TK_COMPLEX:
                pos++; continue;
            case TK_VOID:     has_void = true; pos++; continue;
            case TK_BOOL:     has_bool = true; pos++; continue;
            case TK_CHAR_KW:  has_char = true; pos++; continue;
            case TK_SHORT:    has_short = true; pos++; continue;
            case TK_INT_KW:   has_int = true; pos++; continue;
            case TK_LONG:     long_cnt++; pos++; continue;
            case TK_FLOAT_KW: case TK_FLOAT32: has_float = true; pos++; continue;
            case TK_DOUBLE: case TK_FLOAT64: case TK_FLOAT32X: has_double = true; pos++; continue;
            case TK_FLOAT64X: has_double = true; long_cnt = 1; pos++; continue;
            case TK_SIGNED:   has_signed = true; pos++; continue;
            case TK_UNSIGNED: has_unsigned = true; pos++; continue;
            case TK_INT128:   has_int128 = true; pos++; continue;
            case TK_BUILTIN_VA_LIST: custom_tid = TID_VA_LIST; pos++; continue;
            case TK_STRUCT:
            case TK_UNION: {
                // Inline 95% fast-path for forward `struct/union IDENT` (zero __noinline__ call, zero GDDR6 on SMEM hit!)
                if (pos + 1 < end && __ldg(kinds + pos + 1) == TK_IDENT) {
                    uint8_t k2 = (pos + 2 < end) ? __ldg(kinds + pos + 2) : TK_EOF;
                    if (k2 != TK_LBRACE && k2 != TK_ATTRIBUTE) {
                        uint64_t h   = __ldg(cur.vals + pos + 1);
                        uint32_t off = __ldg(cur.offs + pos + 1);
                        uint32_t len = __ldg(cur.lens + pos + 1);
                        uint32_t tid = 0;
                        if (!tu_lookup_tag_tid(env, cur.src, h, cur.src + off, len, tid)) {
                            TypeRec tr{};
                            tr.kind = (k == TK_UNION) ? TY_UNION : TY_STRUCT;
                            tr.is_complete = 0; tr.align = 1; tr.size = 0;
                            tid = tu_alloc_type(env, tr);
                            SymRec sr{};
                            sr.name_hash = h; sr.name_off = off; sr.name_len = len;
                            sr.type_id = tid; sr.kind = SYM_TAG; sr.is_defined = 0;
                            tu_add_sym(env, env.tag_hash, sr);
                        }
                        custom_tid = tid;
                        pos += 2;
                        continue;
                    }
                }
                cur.pos = pos;
                custom_tid = parse_struct_or_union(cur, env, k == TK_UNION, fl, depth + 1);
                pos = cur.pos;
                continue;
            }
            case TK_ENUM: {
                if (pos + 1 < end && __ldg(kinds + pos + 1) == TK_IDENT) {
                    uint8_t k2 = (pos + 2 < end) ? __ldg(kinds + pos + 2) : TK_EOF;
                    if (k2 != TK_LBRACE && k2 != TK_ATTRIBUTE) {
                        uint64_t h   = __ldg(cur.vals + pos + 1);
                        uint32_t off = __ldg(cur.offs + pos + 1);
                        uint32_t len = __ldg(cur.lens + pos + 1);
                        uint32_t tid = 0;
                        if (!tu_lookup_tag_tid(env, cur.src, h, cur.src + off, len, tid)) {
                            TypeRec tr{};
                            tr.kind = TY_ENUM; tr.is_complete = 1; tr.size = 4; tr.align = 4;
                            tid = tu_alloc_type(env, tr);
                            SymRec sr{};
                            sr.name_hash = h; sr.name_off = off; sr.name_len = len;
                            sr.type_id = tid; sr.kind = SYM_TAG; sr.is_defined = 1;
                            tu_add_sym(env, env.tag_hash, sr);
                        }
                        custom_tid = tid;
                        pos += 2;
                        continue;
                    }
                }
                cur.pos = pos;
                custom_tid = parse_enum_spec(cur, env, depth + 1);
                pos = cur.pos;
                continue;
            }
            case TK_TYPEOF: {
                cur.pos = pos + 1;
                if (cur.kind() == TK_LPAREN) {
                    uint32_t save = cur.pos;
                    cur.skip_balanced(TK_LPAREN, TK_RPAREN);
                    uint32_t end_p = (cur.pos > save) ? (cur.pos - 1) : save;
                    TokCursor tc{cur.ts, save + 1, end_p, cur.dscr};
                    uint32_t rtid = resolve_expr_type_id(tc, env, ltabs, depth + 1);
                    custom_tid = (rtid != UINT32_MAX) ? rtid : TID_I64;
                }
                pos = cur.pos;
                continue;
            }
            case TK_IDENT: {
                uint64_t h = __ldg(cur.vals + pos);
                if (h == fnv1a_cstr("__seg_gs")) { fl |= SF_SEG_GS; pos++; continue; }
                if (h == fnv1a_cstr("__seg_fs")) { fl |= SF_SEG_FS; pos++; continue; }
                // Only treat as typedef name if we haven't already seen a type specifier!
                if (custom_tid == UINT32_MAX && !has_void && !has_bool && !has_char &&
                    !has_short && !has_int && !has_float && !has_double && !has_signed &&
                    !has_unsigned && long_cnt == 0 && !has_int128) {
                    uint32_t off = __ldg(cur.offs + pos);
                    uint32_t len = __ldg(cur.lens + pos);
                    if (ltabs) {
                        int32_t ltid = ltabs->find(cur.src, h, cur.src + off, len);
                        if (ltid >= 0) {
                            custom_tid = (uint32_t)ltid;
                            pos++;
                            continue;
                        }
                    }
                    uint32_t td_tid = 0;
                    if (tu_lookup_typedef_tid(env, cur.src, h, cur.src + off, len, td_tid)) {
                        custom_tid = td_tid;
                        pos++;
                        continue;
                    }
                }
                goto done_specs;
            }
            default:
                goto done_specs;
        }
    }
done_specs:
    cur.pos = pos;
    out_flags = fl;
    out_align = al;
    uint32_t res_tid = TID_I32;
    if (attr && attr->mode_bytes > 0) {
        if (attr->mode_bytes == 1) res_tid = has_unsigned ? TID_U8 : TID_I8;
        else if (attr->mode_bytes == 2) res_tid = has_unsigned ? TID_U16 : TID_I16;
        else if (attr->mode_bytes == 4) res_tid = has_unsigned ? TID_U32 : TID_I32;
        else if (attr->mode_bytes == 8) res_tid = has_unsigned ? TID_U64 : TID_I64;
    } else if (custom_tid != UINT32_MAX) {
        res_tid = custom_tid;
    } else if (has_void)   res_tid = TID_VOID;
    else if (has_bool)   res_tid = TID_BOOL;
    else if (has_float)  res_tid = TID_F32;
    else if (has_double) res_tid = (long_cnt > 0) ? TID_F80 : TID_F64;
    else if (has_char)   res_tid = (has_unsigned || (!has_signed && (env.compile_flags & CF_UNSIGNED_CHAR))) ? TID_U8 : TID_I8;
    else if (has_short)  res_tid = has_unsigned ? TID_U16 : TID_I16;
    else if (has_int128) res_tid = has_unsigned ? TID_U128 : TID_I128;
    else if (long_cnt >= 1) res_tid = has_unsigned ? TID_U64 : TID_I64;
    else if (has_unsigned) res_tid = TID_U32;
    if (fl & (SF_SEG_GS | SF_SEG_FS)) {
        if (res_tid < env.max_types && !env.types[res_tid].is_complete &&
            (env.types[res_tid].kind == TY_STRUCT || env.types[res_tid].kind == TY_UNION)) {
            ensure_type_complete(env, cur.ts, res_tid, cur.dscr, 0);
        }
        res_tid = tu_make_addr_space(env, res_tid, (fl & SF_SEG_GS) ? 1 : 2);
    }
    return res_tid;
}

// ============================================================
// C99 Declarator Parser (pointers, arrays, function prototypes, grouped (*p)(...))
// ============================================================
// Uses a clean 2-step wrapper stack so `int (*fp[4])(int, char*)` builds the exact type bottom-up!
// Compact 8-byte DeclSuffix (3x smaller CUDA local stack frame on every recursive declarator!)
struct DeclSuffix {
    uint8_t  kind;   // 1 = array, 2 = func
    uint8_t  flags;  // bit 0 = array_complete / variadic
    uint16_t pcnt;   // for func: param count
    uint32_t data;   // for array: array_len; for func: pstart
};

static __device__ __noinline__ uint32_t parse_declarator(
    TokCursor& cur, TuEnv& env, uint32_t base_tid, uint32_t& out_name_tok, bool allow_abstract, int depth,
    const LocalTypedefTable* ltabs,
    uint16_t* io_flags, uint16_t* io_align, DeclAttrInfo* io_attr)
{
    if (depth > 24) return base_tid;
    uint16_t df = 0, da = 0;
    uint16_t& rf = io_flags ? *io_flags : df;
    uint16_t& ra = io_align ? *io_align : da;
    uint8_t k0 = cur.kind();
    if (k0 == TK_ATTRIBUTE || k0 == TK_EXTENSION || k0 == TK_NORETURN || k0 == TK_THREAD || k0 == TK_ALIGNAS || k0 == TK_ASM) {
        skip_gnu_attrs(cur, env, rf, ra, io_attr ? &io_attr->asm_off : nullptr, io_attr ? &io_attr->asm_len : nullptr, io_attr);
    }

    // 1. Leading pointer stars `* [const|volatile|restrict|__attribute__(...)]*`
    uint32_t cur_tid = base_tid;
    while (cur.match(TK_STAR)) {
        cur_tid = tu_make_ptr(env, cur_tid);
        while (true) {
            uint8_t pk = cur.kind();
            if (pk == TK_CONST || pk == TK_VOLATILE || pk == TK_RESTRICT) cur.pos++;
            else if (pk == TK_ATTRIBUTE || pk == TK_EXTENSION || pk == TK_NORETURN || pk == TK_ALIGNAS) {
                skip_gnu_attrs(cur, env, rf, ra, io_attr ? &io_attr->asm_off : nullptr, io_attr ? &io_attr->asm_len : nullptr, io_attr);
            }
            else break;
        }
    }

    // 2. Direct declarator core: either `( nested_declarator )` or `IDENT` or empty (abstract)
    bool has_grouped = false;
    uint32_t group_start = 0, group_end = 0;

    uint8_t ck = cur.kind();
    if (ck == TK_IDENT) {
        out_name_tok = cur.pos++;
        // Zero-stack fast-path: simple scalar/pointer var or param (e.g. `int x`, `struct foo *p`)!
        uint8_t nk = cur.kind();
        if (nk != TK_LBRACK && nk != TK_LPAREN) return cur_tid;
    } else if (ck == TK_LPAREN) {
        // Disambiguate `(int a, ...)` (function params on abstract declarator) vs `(*fp)(...)` (grouped declarator)
        uint32_t next_pos = cur.pos + 1;
        bool is_func_params = false;
        if (allow_abstract) {
            if (next_pos < cur.end && cur.kinds[next_pos] == TK_RPAREN) {
                is_func_params = true;
            } else {
                TokCursor probe{cur.ts, next_pos, cur.end};
                if (is_type_start(probe, env) || probe.kind() == TK_ELLIPSIS) is_func_params = true;
            }
        }
        if (!is_func_params) {
            has_grouped = true;
            group_start = cur.pos + 1;
            cur.skip_balanced(TK_LPAREN, TK_RPAREN);
            group_end = cur.pos - 1;
        }
    } else if (ck != TK_LBRACK) {
        // Abstract scalar/pointer with no suffixes -> return immediately!
        return cur_tid;
    }

    // 3. Suffixes: `[N]` arrays and `(params...)` functions
    DeclSuffix sufs[12];
    int nsuf = 0;

    while (cur.pos < cur.end && nsuf < 12) {
        if (cur.kind() == TK_LBRACK) {
            cur.pos++;
            while (cur.kind() == TK_STATIC || cur.kind() == TK_CONST || cur.kind() == TK_RESTRICT || cur.kind() == TK_VOLATILE) cur.pos++;
            DeclSuffix sf{};
            sf.kind = 1;
            if (cur.kind() == TK_RBRACK) {
                sf.flags = 0; sf.data = 0;
                cur.pos++;
            } else if (cur.kind() == TK_STAR && cur.kind(1) == TK_RBRACK) {
                sf.flags = 0; sf.data = 0;
                cur.pos += 2;
            } else {
                int64_t len = ltabs ? eval_const_expr_lt(cur, env, ltabs, depth + 1)
                                    : parse_const_expr(cur, env, depth + 1);
                if (len < 0) len = 0;
                sf.flags = 1;
                sf.data = (uint32_t)len;
                cur.match(TK_RBRACK);
            }
            sufs[nsuf++] = sf;
        } else if (cur.kind() == TK_LPAREN) {
            cur.pos++;
            DeclSuffix sf{};
            sf.kind = 2;
            DeclScratchHdr* ds = (DeclScratchHdr*)cur.dscr;
            uint32_t pmark = ds ? ds->param_sp : 0;
            uint32_t pcap_tot = ds ? (ds->param_cap ? ds->param_cap : (ds->is_hdr_only ? 0u : 256u)) : 0u;
            uint32_t pcap  = (ds && pmark < pcap_tot) ? (pcap_tot - pmark) : 0u;
            uint32_t max_lp = (pcap < 32u) ? pcap : 32u;
            FuncParamRec* pbase_ptr = ds ? (ds->pbuf ? ds->pbuf : (ds->is_hdr_only ? nullptr : ((DeclScratch*)ds)->param_stack)) : nullptr;
            FuncParamRec* lp = pbase_ptr ? (pbase_ptr + pmark) : nullptr;
            if (ds) ds->param_sp = pmark + max_lp;
            int np = 0;
            bool variadic = false;

            if (cur.kind() == TK_VOID && cur.kind(1) == TK_RPAREN) {
                cur.pos += 2; // (void) -> 0 params
            } else if (cur.kind() == TK_RPAREN) {
                cur.pos++; // () -> unspecified/0 params
            } else {
                const uint8_t* kinds = cur.kinds;
                uint32_t end_p = cur.end;
                while (cur.pos < end_p && __ldg(kinds + cur.pos) != TK_RPAREN) {
                    if (cur.match(TK_ELLIPSIS)) { variadic = true; break; }
                    // Inline 85% fast-path for simple parameters (`[const|volatile] <builtin|typedef|struct tag> [*] [IDENT] [,|)]`)
                    // Eliminates 2 __noinline__ recursive calls per parameter!
                    uint32_t p = cur.pos;
                    uint32_t ptid = UINT32_MAX;
                    uint32_t pntok = UINT32_MAX;
                    bool fast_param = false;
                    {
                        bool hv = false, hb = false, hc = false, hs = false, hi = false, hf = false, hd = false, hsg = false, hu = false;
                        int lc = 0;
                        uint32_t ctid = UINT32_MAX;
                        bool ok = true;
                        while (p < end_p) {
                            uint8_t pk = __ldg(kinds + p);
                            if (pk == TK_CONST || pk == TK_VOLATILE || pk == TK_RESTRICT || pk == TK_REGISTER) { p++; continue; }
                            if (pk == TK_VOID) { hv = true; p++; continue; }
                            if (pk == TK_BOOL) { hb = true; p++; continue; }
                            if (pk == TK_CHAR_KW) { hc = true; p++; continue; }
                            if (pk == TK_SHORT) { hs = true; p++; continue; }
                            if (pk == TK_INT_KW) { hi = true; p++; continue; }
                            if (pk == TK_LONG) { lc++; p++; continue; }
                            if (pk == TK_FLOAT_KW || pk == TK_FLOAT32) { hf = true; p++; continue; }
                            if (pk == TK_DOUBLE || pk == TK_FLOAT64 || pk == TK_FLOAT32X) { hd = true; p++; continue; }
                            if (pk == TK_FLOAT64X) { hd = true; lc = 1; p++; continue; }
                            if (pk == TK_SIGNED) { hsg = true; p++; continue; }
                            if (pk == TK_UNSIGNED) { hu = true; p++; continue; }
                            if ((pk == TK_STRUCT || pk == TK_UNION || pk == TK_ENUM) && p + 1 < end_p && __ldg(kinds + p + 1) == TK_IDENT) {
                                uint8_t k2 = (p + 2 < end_p) ? __ldg(kinds + p + 2) : TK_EOF;
                                if (k2 != TK_LBRACE && k2 != TK_ATTRIBUTE && ctid == UINT32_MAX) {
                                    uint64_t th = __ldg(cur.vals + p + 1);
                                    uint32_t to = __ldg(cur.offs + p + 1);
                                    uint32_t tl = __ldg(cur.lens + p + 1);
                                    uint32_t tid = 0;
                                    if (!tu_lookup_tag_tid(env, cur.src, th, cur.src + to, tl, tid)) {
                                        TypeRec tr{};
                                        tr.kind = (pk == TK_ENUM) ? TY_ENUM : ((pk == TK_UNION) ? TY_UNION : TY_STRUCT);
                                        tr.is_complete = (pk == TK_ENUM) ? 1 : 0;
                                        tr.align = (pk == TK_ENUM) ? 4 : 1;
                                        tr.size  = (pk == TK_ENUM) ? 4 : 0;
                                        tid = tu_alloc_type(env, tr);
                                        SymRec sr{};
                                        sr.name_hash = th; sr.name_off = to; sr.name_len = tl;
                                        sr.type_id = tid; sr.kind = SYM_TAG; sr.is_defined = (pk == TK_ENUM) ? 1 : 0;
                                        tu_add_sym(env, env.tag_hash, sr);
                                    }
                                    ctid = tid;
                                    p += 2;
                                    continue;
                                }
                                ok = false; break;
                            }
                            if (pk == TK_IDENT && ctid == UINT32_MAX && !hv && !hb && !hc && !hs && !hi && !hf && !hd && !hsg && !hu && lc == 0) {
                                uint32_t td_tid = 0;
                                if (tu_lookup_typedef_tid(env, cur.src, __ldg(cur.vals + p), cur.src + __ldg(cur.offs + p), __ldg(cur.lens + p), td_tid)) {
                                    ctid = td_tid;
                                    p++;
                                    continue;
                                }
                                break;
                            }
                            if (pk == TK_STAR || pk == TK_IDENT || pk == TK_COMMA || pk == TK_RPAREN) break;
                            ok = false; break;
                        }
                        if (ok) {
                            uint32_t pbase = (ctid != UINT32_MAX) ? ctid :
                                             hv ? TID_VOID : hb ? TID_BOOL : hf ? TID_F32 :
                                             hd ? (lc > 0 ? TID_F80 : TID_F64) :
                                             hc ? ((hu || (!hsg && (env.compile_flags & CF_UNSIGNED_CHAR))) ? TID_U8 : TID_I8) :
                                             hs ? (hu ? TID_U16 : TID_I16) :
                                             (lc >= 1) ? (hu ? TID_U64 : TID_I64) :
                                             hu ? TID_U32 : TID_I32;
                            while (p < end_p && __ldg(kinds + p) == TK_STAR) {
                                pbase = tu_make_ptr(env, pbase);
                                p++;
                                while (p < end_p) {
                                    uint8_t qk = __ldg(kinds + p);
                                    if (qk == TK_CONST || qk == TK_VOLATILE || qk == TK_RESTRICT) p++;
                                    else break;
                                }
                            }
                            if (p < end_p && __ldg(kinds + p) == TK_IDENT) {
                                pntok = p++;
                            }
                            uint8_t endk = (p < end_p) ? __ldg(kinds + p) : TK_EOF;
                            if (endk == TK_COMMA || endk == TK_RPAREN) {
                                ptid = pbase;
                                cur.pos = p;
                                fast_param = true;
                            }
                        }
                    }
                    if (!fast_param) {
                        uint16_t pf = 0, pa = 0;
                        uint32_t pbase = parse_type_specifiers(cur, env, pf, pa, depth + 1);
                        pntok = UINT32_MAX;
                        ptid = parse_declarator(cur, env, pbase, pntok, true, depth + 1);
                        uint8_t ak = cur.kind();
                        if (ak == TK_ATTRIBUTE || ak == TK_EXTENSION || ak == TK_NORETURN || ak == TK_THREAD || ak == TK_ALIGNAS || ak == TK_ASM) {
                            skip_gnu_attrs(cur, env, pf, pa);
                        }
                    }
                    // Parameter array/function decay (C99 §6.7.5.3)
                    uint8_t pk = env.types[ptid].kind;
                    if (pk == TY_ARRAY) ptid = tu_make_ptr(env, env.types[ptid].base);
                    else if (pk == TY_FUNC) ptid = tu_make_ptr(env, ptid);
                    else if (pk == TY_VA_LIST) ptid = TID_VOIDPTR;
                    if ((uint32_t)np < max_lp && lp) {
                        FuncParamRec pr{};
                        pr.type_id = ptid;
                        if (pntok != UINT32_MAX) {
                            pr.name_hash = __ldg(cur.vals + pntok);
                            pr.name_off  = __ldg(cur.offs + pntok);
                            pr.name_len  = __ldg(cur.lens + pntok);
                        }
                        lp[np++] = pr;
                    }
                    if (!cur.match(TK_COMMA)) break;
                }
                cur.match(TK_RPAREN);
            }
            uint32_t pstart = env.single_threaded ? (env.num_params += (uint32_t)np, env.num_params - (uint32_t)np)
                                                  : atomicAdd(&env.num_params, (uint32_t)np);
            for (int k = 0; k < np; k++) {
                if (pstart + (uint32_t)k < env.max_params) env.params[pstart + (uint32_t)k] = lp[k];
            }
            if (ds) ds->param_sp = pmark;
            uint32_t stored_np = (pstart < env.max_params) ? ((pstart + (uint32_t)np <= env.max_params) ? (uint32_t)np : (env.max_params - pstart)) : 0;
            sf.data = (stored_np > 0) ? pstart : 0;
            sf.pcnt = (uint16_t)stored_np;
            sf.flags = variadic ? 1 : 0;
            sufs[nsuf++] = sf;
        } else {
            break;
        }
    }

    // Apply suffixes RIGHT-TO-LEFT so `int a[4][8]` becomes array(4, array(8, int))!
    uint32_t wrapped = cur_tid;
    for (int i = nsuf - 1; i >= 0; i--) {
        if (sufs[i].kind == 1) {
            if (env.single_threaded && (sufs[i].flags & 1) != 0) {
                uint8_t wk = env.types[wrapped].kind;
                if ((wk == TY_STRUCT || wk == TY_UNION) && !env.types[wrapped].is_complete && env.types[wrapped].base > 0) {
                    ensure_type_complete(env, cur.ts, wrapped, (DeclScratchHdr*)cur.dscr, 0);
                }
            }
            wrapped = tu_make_array(env, wrapped, sufs[i].data, (sufs[i].flags & 1) != 0);
        } else if (sufs[i].kind == 2) {
            TypeRec ft{};
            ft.kind = TY_FUNC; ft.is_complete = 1; ft.size = 8; ft.align = 8;
            ft.base = wrapped;
            ft.members_start = sufs[i].data;
            ft.members_count = sufs[i].pcnt;
            ft.is_variadic = (sufs[i].flags & 1) ? 1 : 0;
            wrapped = tu_alloc_type(env, ft);
        }
    }

    if (has_grouped) {
        TokCursor gcur{cur.ts, group_start, group_end, cur.dscr};
        wrapped = parse_declarator(gcur, env, wrapped, out_name_tok, allow_abstract, depth + 1, ltabs, io_flags, io_align, io_attr);
    }
    return wrapped;
}

static __device__ __noinline__ uint32_t parse_type_name(TokCursor& cur, TuEnv& env, int depth,
    const LocalTypedefTable* ltabs) {
    uint16_t fl = 0, al = 0;
    uint32_t base = parse_type_specifiers(cur, env, fl, al, depth + 1, ltabs);
    uint32_t dummy = UINT32_MAX;
    return parse_declarator(cur, env, base, dummy, true, depth + 1, ltabs);
}

