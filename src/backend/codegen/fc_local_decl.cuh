#pragma once
// Included by backend/codegen/func_compiler.cuh (out-of-class template members)


// ---- Local Aggregate / Scalar / Designated Initializer Codegen ----
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_zero_stack(int32_t rbp_off, uint32_t sz) {
    if (sz == 0) return;
    if (sz <= 32) {
        a.xor_rr32(RAX, RAX);
        uint32_t off = 0;
        while (off + 8 <= sz) { a.mov_mr64(RBP, rbp_off + (int32_t)off, RAX); off += 8; }
        while (off + 4 <= sz) { a.mov_mr32(RBP, rbp_off + (int32_t)off, RAX); off += 4; }
        while (off < sz) { a.mov_mr8(RBP, rbp_off + (int32_t)off, RAX); off++; }
    } else {
        a.push(RDI); a.push(RCX);
        a.lea(RDI, RBP, rbp_off, sz);
        a.xor_rr32(RAX, RAX);
        a.mov_ri64(RCX, sz);
        a.rep_stosb();
        a.pop(RCX); a.pop(RDI);
    }
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_local_init(uint32_t tid, int32_t base_rbp_off, bool zero_done, int depth) {
    if (depth > 128) return;
    // Strip C99 compound literal prefix `(raw_spinlock_t){...}` and parenthesized `((kernel_cap_t){...})`!
    // ONLY when initializing an aggregate/array AND the compound literal is the ENTIRE initializer (no trailing `.field` or binary ops!).
    const TypeRec& t = env->types[tid];
    int clit_parens = 0;
    if (cur.kind() == TK_LPAREN && (ty_is_agg(t) || t.kind == TY_ARRAY)) {
        TokCursor probe{cur.ts, cur.pos, cur.end, cur.dscr};
        LocalTypedefTable lt_c = get_ltabs();
        int np = 0;
        while (probe.kind() == TK_LPAREN) {
            TokCursor tp{probe.ts, probe.pos + 1, probe.end, probe.dscr};
            if (is_type_start(tp, *env, &lt_c)) {
                probe.pos++;
                uint32_t ctid = parse_type_name(probe, *env, depth + 1, &lt_c);
                if (probe.match(TK_RPAREN) && probe.kind() == TK_LBRACE) {
                    uint32_t lb_pos = probe.pos;
                    probe.skip_balanced(TK_LBRACE, TK_RBRACE);
                    bool ok_p = true;
                    for (int pk = 0; pk < np; pk++) {
                        if (!probe.match(TK_RPAREN)) { ok_p = false; break; }
                    }
                    uint8_t ak = probe.kind();
                    if (ok_p && (ak == TK_COMMA || ak == TK_RBRACE || ak == TK_SEMI || ak == TK_EOF) &&
                        ctid < env->max_types && env->types[ctid].kind == t.kind &&
                        (t.kind == TY_ARRAY || env->types[ctid].size == t.size)) {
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
    if (t.kind == TY_ARRAY && (env->types[t.base].kind == TY_I8 || env->types[t.base].kind == TY_U8) && cur.kind() == TK_STR) {
        if (!zero_done) emit_zero_stack(base_rbp_off, t.size);
        uint32_t slen = 0;
        uint32_t roff = emit_string_to_rodata(cur, *env, slen);
        uint32_t copy_n = (slen < t.size) ? slen : t.size;
        a.push(RDI); a.push(RSI); a.push(RCX);
        a.lea_rip_reloc(RSI, roff, 0, REL_RODATA);
        a.lea(RDI, RBP, base_rbp_off, t.size ? t.size : 8);
        a.mov_ri64(RCX, copy_n);
        a.rep_movsb();
        a.pop(RCX); a.pop(RSI); a.pop(RDI);
        return;
    }

    if (cur.kind() == TK_LBRACE) {
        if (!zero_done && t.size > 0) emit_zero_stack(base_rbp_off, t.size);
        cur.pos++;
        if (t.kind == TY_ARRAY) {
            uint32_t esz = env->types[t.base].size;
            uint32_t idx = 0;
            while (cur.pos < cur.end && cur.kind() != TK_RBRACE) {
                uint32_t range_hi = UINT32_MAX;
                if (cur.kind() == TK_LBRACK) {
                    cur.pos++;
                    idx = (uint32_t)parse_const_expr(cur, *env, 0);
                    if (cur.match(TK_ELLIPSIS)) range_hi = (uint32_t)parse_const_expr(cur, *env, 0);
                    cur.match(TK_RBRACK);
                    if (cur.kind() == TK_DOT || cur.kind() == TK_LBRACK) {
                        int32_t cur_off = base_rbp_off + (int32_t)(idx * esz);
                        uint32_t cur_tid = t.base;
                        while (cur.kind() == TK_DOT || cur.kind() == TK_LBRACK) {
                            if (cur.match(TK_DOT) && cur.kind() == TK_IDENT) {
                                FieldRec sf{}; uint32_t sex = 0;
                                if (tu_find_field(*env, cur.ts->d_src, cur_tid, cur.tok_val(), cur.tok_str(), cur.tok_len(), sf, sex)) {
                                    cur_off += (int32_t)(sf.offset + sex); cur_tid = sf.type_id;
                                }
                                cur.pos++;
                            } else if (cur.match(TK_LBRACK)) {
                                uint32_t si = (uint32_t)parse_const_expr(cur, *env, 0);
                                cur.match(TK_RBRACK);
                                if (env->types[cur_tid].kind == TY_ARRAY) {
                                    cur_tid = env->types[cur_tid].base;
                                    cur_off += (int32_t)(si * env->types[cur_tid].size);
                                }
                            }
                        }
                        cur.match(TK_ASSIGN);
                        gen_local_init(cur_tid, cur_off, true, depth + 1);
                        idx++;
                        if (!cur.match(TK_COMMA)) break;
                        continue;
                    }
                    cur.match(TK_ASSIGN);
                }
                if (range_hi != UINT32_MAX && range_hi >= idx) {
                    uint32_t save_v = cur.pos, after_v = save_v;
                    uint32_t lim = (range_hi < t.array_len) ? range_hi : (t.array_len ? t.array_len - 1 : 0);
                    for (uint32_t ri = idx; ri <= lim && ri < idx + 256u; ri++) {
                        cur.pos = save_v;
                        gen_local_init(t.base, base_rbp_off + (int32_t)(ri * esz), true, depth + 1);
                        after_v = cur.pos;
                    }
                    if (after_v == save_v) {
                        if (cur.kind() == TK_LBRACE) cur.skip_balanced(TK_LBRACE, TK_RBRACE);
                        else gen_assign(depth + 1);
                    } else cur.pos = after_v;
                    idx = range_hi + 1;
                    if (!cur.match(TK_COMMA)) break;
                    continue;
                }
                if (idx < t.array_len) {
                    gen_local_init(t.base, base_rbp_off + (int32_t)(idx * esz), true, depth + 1);
                } else {
                    if (cur.kind() == TK_LBRACE) cur.skip_balanced(TK_LBRACE, TK_RBRACE);
                    else gen_assign(depth + 1);
                }
                idx++;
                if (!cur.match(TK_COMMA)) break;
            }
        } else if (t.kind == TY_STRUCT || t.kind == TY_UNION) {
            uint32_t fidx = 0;
            while (cur.pos < cur.end && cur.kind() != TK_RBRACE) {
                if (cur.kind() == TK_DOT) {
                    cur.pos++;
                    FieldRec df{}; uint32_t dex = 0;
                    bool found_f = false, direct_f = false;
                    if (cur.kind() == TK_IDENT) {
                        for (uint32_t k = 0; k < t.members_count; k++) {
                            const FieldRec& cf = env->fields[t.members_start + k];
                            if (!cf.is_anon && cf.name_hash == cur.tok_val() && cf.name_len == cur.tok_len() &&
                                dev_streq(tu_str_ptr(*env, cur.ts->d_src, cf.name_off), cf.name_len, cur.tok_str(), cur.tok_len())) {
                                fidx = k; df = cf; dex = 0; found_f = true; direct_f = true; break;
                            }
                        }
                        if (!found_f) {
                            found_f = tu_find_field(*env, cur.ts->d_src, tid, cur.tok_val(), cur.tok_str(), cur.tok_len(), df, dex);
                        }
                        cur.pos++;
                    }
                    if (cur.kind() == TK_DOT || cur.kind() == TK_LBRACK || (found_f && !direct_f)) {
                        int32_t cur_off = base_rbp_off + (found_f ? (int32_t)(df.offset + dex) : 0);
                        uint32_t cur_tid = found_f ? df.type_id : TID_I32;
                        uint8_t bw = found_f ? df.bit_width : 0;
                        uint8_t bo = found_f ? df.bit_offset : 0;
                        while (cur.kind() == TK_DOT || cur.kind() == TK_LBRACK) {
                            if (cur.match(TK_DOT) && cur.kind() == TK_IDENT) {
                                FieldRec sf{}; uint32_t sex = 0;
                                if (tu_find_field(*env, cur.ts->d_src, cur_tid, cur.tok_val(), cur.tok_str(), cur.tok_len(), sf, sex)) {
                                    cur_off += (int32_t)(sf.offset + sex); cur_tid = sf.type_id; bw = sf.bit_width; bo = sf.bit_offset;
                                }
                                cur.pos++;
                            } else if (cur.match(TK_LBRACK)) {
                                uint32_t si = (uint32_t)parse_const_expr(cur, *env, 0);
                                cur.match(TK_RBRACK);
                                if (env->types[cur_tid].kind == TY_ARRAY) {
                                    cur_tid = env->types[cur_tid].base;
                                    cur_off += (int32_t)(si * env->types[cur_tid].size);
                                    bw = 0; bo = 0;
                                }
                            }
                        }
                        cur.match(TK_ASSIGN);
                        if (found_f) {
                            if (bw > 0) {
                                ExprVal ev = gen_assign(depth + 1);
                                emit_cast(ty_decay(*env, ev.type_id), cur_tid);
                                a.lea(RCX, RBP, cur_off, env->types[cur_tid].size ? env->types[cur_tid].size : 8);
                                emit_bitfield_store(cur_tid, RCX, bo, bw);
                            } else {
                                gen_local_init(cur_tid, cur_off, true, depth + 1);
                            }
                        } else {
                            if (cur.kind() == TK_LBRACE) cur.skip_balanced(TK_LBRACE, TK_RBRACE);
                            else gen_assign(depth + 1);
                        }
                        if (!cur.match(TK_COMMA)) break;
                        continue;
                    }
                    cur.match(TK_ASSIGN);
                }
                if (fidx < t.members_count) {
                    const FieldRec& f = env->fields[t.members_start + fidx];
                    if (f.bit_width > 0) {
                        ExprVal ev = gen_assign(depth + 1);
                        emit_cast(ty_decay(*env, ev.type_id), f.type_id);
                        a.lea(RCX, RBP, base_rbp_off + (int32_t)f.offset, env->types[f.type_id].size ? env->types[f.type_id].size : 8);
                        emit_bitfield_store(f.type_id, RCX, f.bit_offset, f.bit_width);
                    } else {
                        gen_local_init(f.type_id, base_rbp_off + (int32_t)f.offset, true, depth + 1);
                    }
                    fidx++;
                } else {
                    if (cur.kind() == TK_LBRACE) cur.skip_balanced(TK_LBRACE, TK_RBRACE);
                    else gen_assign(depth + 1);
                }
                if (!cur.match(TK_COMMA)) break;
            }
        } else {
            if (cur.kind() != TK_RBRACE) {
                ExprVal ev = gen_assign(depth + 1);
                emit_cast(ty_decay(*env, ev.type_id), tid);
                emit_store(tid, RBP, base_rbp_off);
            }
        }
        cur.match(TK_RBRACE);
        while (clit_parens > 0 && cur.match(TK_RPAREN)) clit_parens--;
        return;
    }

    // Scalar or struct copy initialization
    ExprVal ev = gen_assign(depth + 1);
    uint32_t etid = ty_decay(*env, ev.type_id);
    if (!ty_is_agg(t) || t.kind == TY_I128 || t.kind == TY_U128) emit_cast(etid, tid);
    emit_store(tid, RBP, base_rbp_off);
}


// ---- Local Declaration Parser inside Function Bodies ----
// O(N) fast counter & emitter for large static local integer array initializers (e.g. FFmpeg xpmdec.c TIMES256(0) 75K toks!)
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::try_count_static_int_array_fast(uint32_t& out_cnt) const {
    const uint32_t* dm = cur.ts->d_match;
    if (!dm || cur.kind() != TK_LBRACE) return false;
    uint32_t rb = __ldg(dm + cur.pos);
    if (rb == UINT32_MAX || rb >= cur.end || (rb - cur.pos) < 64u) return false;
    uint32_t p = cur.pos + 1u;
    uint32_t cur_idx = 0u, max_len = 0u;
    while (p < rb) {
        uint8_t k = __ldg(cur.kinds + p);
        if (k == TK_LBRACK) {
            uint32_t rbr = __ldg(dm + p);
            if (rbr == UINT32_MAX || rbr >= rb || rbr <= p + 1u) return false;
            int64_t iv = 0;
            if (try_eval_fast_const(p + 1u, rbr, iv) != 1 || iv < 0 || iv > 65536LL) return false;
            cur_idx = (uint32_t)iv;
            p = rbr + 1u;
            if (p < rb && __ldg(cur.kinds + p) == TK_ASSIGN) p++;
        } else if (k == TK_DOT || k == TK_LBRACE) {
            return false;
        }
        if (p >= rb) break;
        // Skip value expression to top-level `,` or `rb` using O(1) d_match jumps!
        int pd = 0, bd = 0, sd = 0;
        while (p < rb) {
            uint8_t vk = __ldg(cur.kinds + p);
            if (vk == TK_LPAREN || vk == TK_LBRACE || vk == TK_LBRACK) {
                uint32_t m = __ldg(dm + p);
                if (m != UINT32_MAX && m < rb) { p = m + 1u; continue; }
                if (vk == TK_LPAREN) pd++; else if (vk == TK_LBRACE) bd++; else sd++;
            } else if (vk == TK_RPAREN) pd--;
            else if (vk == TK_RBRACE) bd--;
            else if (vk == TK_RBRACK) sd--;
            else if (vk == TK_COMMA && pd == 0 && bd == 0 && sd == 0) break;
            p++;
        }
        cur_idx++;
        if (cur_idx > max_len) max_len = cur_idx;
        if (p < rb && __ldg(cur.kinds + p) == TK_COMMA) p++;
    }
    out_cnt = max_len;
    return true;
}


// Fast iterative Shunting-Yard double evaluator for static float/Q30 table initializers (e.g. FFmpeg ps_tableinit!)
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::try_eval_fast_const_fp(uint32_t s, uint32_t e, double& out_d) const {
    double vst[24];
    uint8_t ost[24]; // 0='(', 1='+', 2='-', 3='*', 4='/', 200=u+, 201=u-, 202=(int), 203=(float), 204=(double)
    vst[0] = 0.0; ost[0] = 0u;
    int vsp = 0, osp = 0;
    bool expect_val = true;
    auto prec = [](uint8_t op) -> int {
        if (op >= 200u) return 4;
        if (op == 3u || op == 4u) return 3;
        if (op == 1u || op == 2u) return 2;
        return 0;
    };
    auto apply_top = [&]() -> bool {
        uint8_t op = ost[--osp];
        if (op >= 200u) {
            if (vsp < 1) return false;
            if (op == 201u) vst[vsp - 1] = -vst[vsp - 1];
            else if (op == 202u) vst[vsp - 1] = (double)(int64_t)vst[vsp - 1];
            else if (op == 203u) vst[vsp - 1] = (double)(float)vst[vsp - 1];
            return true;
        }
        if (vsp < 2) return false;
        double r = vst[--vsp], l = vst[vsp - 1];
        if (op == 1u) vst[vsp - 1] = l + r;
        else if (op == 2u) vst[vsp - 1] = l - r;
        else if (op == 3u) vst[vsp - 1] = l * r;
        else if (op == 4u) { if (r == 0.0) return false; vst[vsp - 1] = l / r; }
        else return false;
        return true;
    };
    for (uint32_t p = s; p < e; p++) {
        uint8_t k = __ldg(cur.kinds + p);
        if (expect_val) {
            if (k == TK_FLOAT) {
                if (vsp >= 24) return false;
                uint64_t bits = __ldg(cur.vals + p);
                double dv; memcpy(&dv, &bits, 8);
                if (__ldg(cur.ts->d_flags + p) & TF_FLOAT32) dv = (double)(float)dv;
                vst[vsp++] = dv; expect_val = false;
            } else if (k == TK_INT) {
                if (vsp >= 24) return false;
                vst[vsp++] = (double)__ldg(cur.vals + p); expect_val = false;
            } else if (k == TK_LPAREN) {
                // Check simple scalar cast: `(int)`, `(float)`, `(double)`
                if (p + 2u < e && __ldg(cur.kinds + p + 2u) == TK_RPAREN) {
                    uint8_t tk1 = __ldg(cur.kinds + p + 1u);
                    if (tk1 == TK_INT_KW || tk1 == TK_FLOAT_KW || tk1 == TK_DOUBLE) {
                        if (osp >= 24) return false;
                        ost[osp++] = (tk1 == TK_INT_KW) ? 202u : (tk1 == TK_FLOAT_KW) ? 203u : 204u;
                        p += 2u; continue;
                    }
                }
                if (osp >= 24) return false;
                ost[osp++] = 0u;
            } else if (k == TK_PLUS || k == TK_MINUS) {
                if (osp >= 24) return false;
                ost[osp++] = (k == TK_PLUS) ? 200u : 201u;
            } else return false;
        } else {
            if (k == TK_RPAREN) {
                while (osp > 0 && ost[osp - 1] != 0u) { if (!apply_top()) return false; }
                if (osp == 0) return false;
                osp--;
            } else {
                uint8_t mop = (k == TK_PLUS) ? 1u : (k == TK_MINUS) ? 2u : (k == TK_STAR) ? 3u : (k == TK_SLASH) ? 4u : 0u;
                if (mop == 0u) return false;
                int pr = prec(mop);
                while (osp > 0 && ost[osp - 1] != 0u && prec(ost[osp - 1]) >= pr) {
                    if (!apply_top()) return false;
                }
                if (osp >= 24) return false;
                ost[osp++] = mop; expect_val = true;
            }
        }
    }
    if (expect_val) return false;
    while (osp > 0) { if (ost[osp - 1] == 0u || !apply_top()) return false; }
    if (vsp != 1) return false;
    out_d = vst[0];
    return true;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::try_emit_static_int_array_fast(uint32_t doff, uint32_t decl_tid) {
    const uint32_t* dm = cur.ts->d_match;
    if (!dm || cur.kind() != TK_LBRACE) return false;
    const TypeRec& at = env->types[decl_tid];
    if (at.kind != TY_ARRAY) return false;
    const TypeRec& et = env->types[at.base];
    bool is_fp = (et.kind == TY_F32 || et.kind == TY_F64);
    if (!is_fp && (!ty_is_int(et) || (et.size != 1 && et.size != 2 && et.size != 4 && et.size != 8))) return false;
    uint32_t rb = __ldg(dm + cur.pos);
    if (rb == UINT32_MAX || rb >= cur.end || (rb - cur.pos) < 64u) return false;
    uint32_t esz = et.size;
    uint32_t arr_len = at.array_len;
    bool is_bool = (et.kind == TY_BOOL);
    uint32_t p = cur.pos + 1u;
    uint32_t cur_idx = 0u;
    while (p < rb) {
        uint8_t k = __ldg(cur.kinds + p);
        if (k == TK_LBRACK) {
            uint32_t rbr = __ldg(dm + p);
            if (rbr == UINT32_MAX || rbr >= rb || rbr <= p + 1u) return false;
            int64_t iv = 0;
            if (try_eval_fast_const(p + 1u, rbr, iv) != 1 || iv < 0 || iv > 65536LL) return false;
            cur_idx = (uint32_t)iv;
            p = rbr + 1u;
            if (p < rb && __ldg(cur.kinds + p) == TK_ASSIGN) p++;
        } else if (k == TK_DOT || k == TK_LBRACE) {
            return false;
        }
        if (p >= rb) break;
        uint32_t val_s = p;
        int pd = 0, bd = 0, sd = 0;
        while (p < rb) {
            uint8_t vk = __ldg(cur.kinds + p);
            if (vk == TK_LPAREN || vk == TK_LBRACE || vk == TK_LBRACK) {
                uint32_t m = __ldg(dm + p);
                if (m != UINT32_MAX && m < rb) { p = m + 1u; continue; }
                if (vk == TK_LPAREN) pd++; else if (vk == TK_LBRACE) bd++; else sd++;
            } else if (vk == TK_RPAREN) pd--;
            else if (vk == TK_RBRACE) bd--;
            else if (vk == TK_RBRACK) sd--;
            else if (vk == TK_COMMA && pd == 0 && bd == 0 && sd == 0) break;
            p++;
        }
        uint32_t val_e = p;
        uint64_t uv = 0;
        if (is_fp) {
            double dv = 0.0;
            if (!try_eval_fast_const_fp(val_s, val_e, dv)) return false;
            if (et.kind == TY_F32) { float fv = (float)dv; uint32_t fb; memcpy(&fb, &fv, 4); uv = fb; }
            else memcpy(&uv, &dv, 8);
        } else {
            int64_t ev = 0;
            // Iterative short-circuit ternary `cond ? a : b` evaluator using fast Shunting-Yard!
            uint32_t es = val_s, ee = val_e;
            bool fast_ok = false;
            for (int t_iter = 0; t_iter < 32 && es < ee; t_iter++) {
                // Peel outer balanced parentheses
                while (es + 1u < ee && __ldg(cur.kinds + es) == TK_LPAREN && __ldg(dm + es) == ee - 1u) {
                    es++; ee--;
                }
                // Scan for top-level '?' using O(1) d_match jumps!
                uint32_t qpos = UINT32_MAX;
                for (uint32_t q = es; q < ee; ) {
                    uint8_t qk = __ldg(cur.kinds + q);
                    if (qk == TK_LPAREN || qk == TK_LBRACE || qk == TK_LBRACK) {
                        uint32_t m = __ldg(dm + q);
                        if (m != UINT32_MAX && m < ee) { q = m + 1u; continue; }
                        qpos = UINT32_MAX; break;
                    }
                    if (qk == TK_QUEST) { qpos = q; break; }
                    q++;
                }
                if (qpos == UINT32_MAX) {
                    if (try_eval_fast_const(es, ee, ev) == 1) fast_ok = true;
                    break;
                }
                // Find matching ':' at ternary depth 0
                uint32_t colpos = UINT32_MAX;
                int qd = 0;
                for (uint32_t q = qpos + 1u; q < ee; ) {
                    uint8_t qk = __ldg(cur.kinds + q);
                    if (qk == TK_LPAREN || qk == TK_LBRACE || qk == TK_LBRACK) {
                        uint32_t m = __ldg(dm + q);
                        if (m != UINT32_MAX && m < ee) { q = m + 1u; continue; }
                        break;
                    }
                    if (qk == TK_QUEST) qd++;
                    else if (qk == TK_COLON) {
                        if (qd == 0) { colpos = q; break; }
                        qd--;
                    }
                    q++;
                }
                if (colpos == UINT32_MAX) break;
                int64_t cv = 0;
                if (try_eval_fast_const(es, qpos, cv) != 1) break;
                if (cv != 0) { es = qpos + 1u; ee = colpos; }
                else         { es = colpos + 1u; }
            }
            if (!fast_ok && !is_range_pure_const(val_s, val_e, ev)) {
                double dv = 0.0;
                if (!try_eval_fast_const_fp(val_s, val_e, dv)) return false;
                ev = (int64_t)dv;
            }
            if (is_bool) ev = (ev != 0) ? 1 : 0;
            uv = (uint64_t)ev;
        }
        if (cur_idx < arr_len && doff + (cur_idx + 1u) * esz <= env->data_cap) {
            uint8_t* dst = env->data + doff + cur_idx * esz;
            for (uint32_t b = 0; b < esz; b++) dst[b] = (uint8_t)((uv >> (b * 8u)) & 0xFFu);
        }
        cur_idx++;
        if (p < rb && __ldg(cur.kinds + p) == TK_COMMA) p++;
    }
    cur.pos = rb + 1u;
    return true;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_local_decl(int depth) {
    if (par_in_chunk && scope_depth <= par_root_scope_depth) {
        par_chunk_abort = true;
        return;
    }
    // GNU `__auto_type x = expr;` (used in Linux 6.12.6 min()/max()/clamp()/swap()!)
    if (cur.kind() == TK_AUTO_TYPE || (cur.kind() == TK_CONST && cur.kind(1) == TK_AUTO_TYPE)) {
        if (cur.kind() == TK_CONST) cur.pos++;
        cur.pos++; // consume __auto_type
        if (cur.kind() == TK_IDENT) {
            uint32_t nt = cur.pos++;
            cur.match(TK_ASSIGN);
            uint32_t is = cur.pos;
            ExprVal rhs = gen_assign(depth + 1);
            uint32_t ie = cur.pos;
            uint32_t decl_tid = ty_decay(*env, rhs.type_id);
            const TypeRec& vt = env->types[decl_tid];
            int32_t slot = alloc_stack(vt.size ? vt.size : 8, vt.align ? vt.align : 8);
            emit_store(decl_tid, RBP, slot);
            int64_t l_kval = 0; uint8_t l_kk = 0;
            if (is < ie && !ty_is_agg(vt) && !ty_is_float(vt) && is_range_pure_const(is, ie, l_kval)) {
                l_kk = 1;
            }
            add_local(cur.vals[nt], cur.offs[nt], cur.lens[nt], decl_tid, slot, 0, l_kval, l_kk, -1);
        }
        cur.match(TK_SEMI);
        return;
    }
    // Fast-path: simple primitive scalar local decl `[const] (int|unsigned int|long|unsigned long|float|double|bool) name ( ; | = imm/local ; )`!
    // Skips parse_type_specifiers (75KB) + VLA scan + parse_declarator (98KB) + skip_gnu_attrs + gen_local_init (64KB)!
    {
        uint32_t fp = cur.pos;
        if (fp < cur.end && __ldg(cur.kinds + fp) == TK_CONST) fp++;
        uint32_t ftid = UINT32_MAX;
        if (fp < cur.end) {
            uint8_t fk0 = __ldg(cur.kinds + fp);
            if (fk0 == TK_INT_KW)        { ftid = TID_I32; fp++; }
            else if (fk0 == TK_LONG)     { ftid = TID_I64; fp++; }
            else if (fk0 == TK_FLOAT_KW) { ftid = TID_F32; fp++; }
            else if (fk0 == TK_DOUBLE)   { ftid = TID_F64; fp++; }
            else if (fk0 == TK_BOOL)     { ftid = TID_BOOL; fp++; }
            else if (fk0 == TK_UNSIGNED && fp + 1u < cur.end) {
                uint8_t fk1 = __ldg(cur.kinds + fp + 1u);
                if (fk1 == TK_INT_KW)   { ftid = TID_U32; fp += 2u; }
                else if (fk1 == TK_LONG){ ftid = TID_U64; fp += 2u; }
            }
        }
        if (ftid != UINT32_MAX && fp + 1u < cur.end && __ldg(cur.kinds + fp) == TK_IDENT) {
            uint8_t fk_after = __ldg(cur.kinds + fp + 1u);
            if (fk_after == TK_SEMI) {
                const TypeRec& vt = env->types[ftid];
                int32_t slot = alloc_stack(vt.size ? vt.size : 8, vt.align ? vt.align : 8);
                add_local(__ldg(cur.vals + fp), __ldg(cur.offs + fp), __ldg(cur.lens + fp), ftid, slot, 0, 0, 0, -1);
                cur.pos = fp + 2u;
                return;
            }
            if (fk_after == TK_ASSIGN) {
                uint32_t save_p = cur.pos;
                cur.pos = fp + 2u;
                uint32_t r_next = 0, r_tid = 0; int64_t r_iv = 0; int32_t r_slot = 0;
                if (try_peek_imm_leaf(r_next, r_iv, r_tid) &&
                    r_next < cur.end && __ldg(cur.kinds + r_next) == TK_SEMI &&
                    (ftid != TID_BOOL || r_iv == 0 || r_iv == 1)) {
                    const TypeRec& vt = env->types[ftid];
                    int32_t slot = alloc_stack(vt.size ? vt.size : 8, vt.align ? vt.align : 8);
                    uint8_t l_kk = (!ty_is_float(vt)) ? 1u : 0u;
                    add_local(__ldg(cur.vals + fp), __ldg(cur.offs + fp), __ldg(cur.lens + fp), ftid, slot, 0, r_iv, l_kk, -1);
                    a.mov_ri64(RAX, (uint64_t)r_iv);
                    emit_cast(r_tid, ftid);
                    emit_store(ftid, RBP, slot);
                    cur.pos = r_next + 1u;
                    return;
                }
                if (!is_kernel_model() && try_peek_local_scalar_leaf(r_next, r_slot, r_tid) &&
                    r_next < cur.end && __ldg(cur.kinds + r_next) == TK_SEMI) {
                    const TypeRec& vt = env->types[ftid];
                    int32_t slot = alloc_stack(vt.size ? vt.size : 8, vt.align ? vt.align : 8);
                    add_local(__ldg(cur.vals + fp), __ldg(cur.offs + fp), __ldg(cur.lens + fp), ftid, slot, 0, 0, 0, -1);
                    emit_load(r_tid, RBP, r_slot);
                    emit_cast(r_tid, ftid);
                    emit_store(ftid, RBP, slot);
                    cur.pos = r_next + 1u;
                    return;
                }
                cur.pos = save_p;
            }
        }
    }
    uint16_t flags = 0, align_ov = 0;
    DeclAttrInfo base_attr{};
    LocalTypedefTable lt = get_ltabs();
    uint32_t base_tid = parse_type_specifiers(cur, *env, flags, align_ov, 0, &lt, &base_attr);
    if (cur.match(TK_SEMI)) return;

    while (cur.pos < cur.end && cur.kind() != TK_SEMI && cur.kind() != TK_EOF) {
        // Check for C99 VLA `Type name[runtime_expr]`!
        uint32_t name_tok = UINT32_MAX;
        // Quick check for simple VLA: `IDENT [ non_const_expr ]`
        bool is_vla = false;
        uint32_t decl_tid = base_tid;
        if (cur.kind() == TK_IDENT && cur.kind(1) == TK_LBRACK && cur.kind(2) != TK_RBRACK) {
            // Probe if bracket contains non-constant runtime expression (contains a local var)
            uint32_t p = cur.pos + 2;
            int bd = 1;
            while (p < cur.end && bd > 0) {
                uint8_t pk = cur.ts->d_kind[p];
                if (pk == TK_LBRACK) bd++;
                else if (pk == TK_RBRACK) { bd--; if (bd == 0) break; }
                else if (pk == TK_SIZEOF || pk == TK_ALIGNOF || pk == TK_BUILTIN_OFFSETOF || pk == TK_TYPEOF) {
                    // sizeof(local_var) / alignof / offsetof / typeof are compile-time constants, NOT VLAs!
                    p++;
                    if (p < cur.end && cur.ts->d_kind[p] == TK_LPAREN) {
                        int pd = 1; p++;
                        while (p < cur.end && pd > 0) {
                            uint8_t qk = cur.ts->d_kind[p];
                            if (qk == TK_LPAREN) pd++;
                            else if (qk == TK_RPAREN) pd--;
                            p++;
                        }
                        continue;
                    } else if (p < cur.end && cur.ts->d_kind[p] == TK_IDENT) {
                        p++;
                        continue;
                    }
                    continue;
                }
                else if (pk == TK_IDENT) {
                    int32_t li = find_local(cur.ts->d_val[p], cur.ts->d_src + cur.ts->d_off[p], cur.ts->d_len[p]);
                    if (li >= 0 && sc->locals[li].kind != 2 && sc->locals[li].kind != 3) is_vla = true;
                    else {
                        int32_t gs = tu_find_sym(*env, cur.ts->d_src, env->sym_hash, cur.ts->d_val[p], cur.ts->d_src + cur.ts->d_off[p], cur.ts->d_len[p]);
                        if (gs >= 0 && env->syms[gs].kind == SYM_VAR) is_vla = true;
                    }
                }
                p++;
            }
        }

        if (is_vla) {
            name_tok = cur.pos++;
            cur.match(TK_LBRACK);
            gen_expr(depth + 1); // count in RAX
            cur.match(TK_RBRACK);
            uint32_t esz = env->types[base_tid].size ? env->types[base_tid].size : 1;
            if (esz > 1) a.imul_rri64(RAX, RAX, (int32_t)esz);
            a.add_ri64(RAX, 15);
            a.and_ri64(RAX, -16);
            a.sub_rr64(RSP, RAX);
            int32_t ptr_slot = alloc_stack(8, 8);
            a.mov_mr64(RBP, ptr_slot, RSP);
            add_local(cur.ts->d_val[name_tok], cur.ts->d_off[name_tok], cur.ts->d_len[name_tok],
                      tu_make_ptr(*env, base_tid), ptr_slot, 4);
            if (!cur.match(TK_COMMA)) break;
            continue;
        }

        decl_tid = parse_declarator(cur, *env, base_tid, name_tok, false, 0, &lt);
        DeclAttrInfo dattr = base_attr;
        uint16_t dflags = flags, dalign = align_ov;
        skip_gnu_attrs(cur, *env, dflags, dalign, &dattr.asm_off, &dattr.asm_len, &dattr);

        if (name_tok != UINT32_MAX) {
            uint64_t nh = cur.ts->d_val[name_tok];
            uint32_t no = cur.ts->d_off[name_tok];
            uint32_t nl = cur.ts->d_len[name_tok];

            if (flags & SF_TYPEDEF) {
                add_local(nh, no, nl, decl_tid, 0, 2);
                if (num_ltypedefs < 128) {
                    sc->ltypedefs[num_ltypedefs++] = {nh, tag_cur_off(no), nl, decl_tid};
                }
            } else if (flags & SF_EXTERN || env->types[decl_tid].kind == TY_FUNC) {
                // Extern local declaration -> ensure global sym exists
                int32_t sid = tu_find_sym(*env, cur.ts->d_src, env->sym_hash, nh, cur.ts->d_src + no, nl);
                if (sid < 0) {
                    SymRec sr{};
                    sr.name_hash = nh; sr.name_off = tag_cur_off(no); sr.name_len = nl;
                    sr.type_id = decl_tid;
                    sr.kind = (env->types[decl_tid].kind == TY_FUNC) ? SYM_FUNC : SYM_VAR;
                    sr.linkage = LINK_EXTERN; sr.section = SEC_UNDEF;
                    tu_add_sym(*env, env->sym_hash, sr);
                }
            } else if (flags & SF_STATIC) {
                // Static local variable -> emit into TU .data / .bss with unique synthetic name!
                bool has_init = cur.match(TK_ASSIGN);
                if (has_init && env->types[decl_tid].kind == TY_ARRAY && !env->types[decl_tid].is_complete) {
                    uint32_t cnt = 0;
                    const TypeRec& bt = env->types[env->types[decl_tid].base];
                    if ((!ty_is_int(bt) && !ty_is_float(bt)) || !try_count_static_int_array_fast(cnt)) {
                        cnt = count_init_array_len(cur, *env);
                    }
                    decl_tid = tu_make_array(*env, env->types[decl_tid].base, cnt, true);
                }
                const TypeRec& vt = env->types[decl_tid];
                uint32_t al = (align_ov > vt.align) ? align_ov : (vt.align ? vt.align : 1);
                uint32_t sz = vt.size ? vt.size : 8;
                if (has_init && vt.kind == TY_STRUCT) sz += struct_flex_extra_bytes(cur, *env, decl_tid);

                // Create unique synthetic name "L$<func_sym>$<seq>" in env->synth_names
                uint32_t seq = static_seq++;
                char nbuf[64];
                int npos = 0;
                nbuf[npos++] = '.'; nbuf[npos++] = 'L'; nbuf[npos++] = 's';
                uint32_t v1 = func_sym_id, v2 = seq;
                char tmp[16]; int k = 0;
                do { tmp[k++] = '0' + (v1 % 10); v1 /= 10; } while (v1);
                while (k--) nbuf[npos++] = tmp[k];
                nbuf[npos++] = '_'; k = 0;
                do { tmp[k++] = '0' + (v2 % 10); v2 /= 10; } while (v2);
                while (k--) nbuf[npos++] = tmp[k];

                uint32_t soff = atomicAdd(&env->synth_used, (uint32_t)npos + 1);
                if (soff + npos < env->synth_cap) {
                    for (int c = 0; c < npos; c++) env->synth_names[soff + c] = nbuf[c];
                    env->synth_names[soff + npos] = '\0';
                }

                SymRec sr{};
                sr.name_hash = fnv1a_hash(nbuf, (uint32_t)npos);
                sr.name_off  = soff | 0x80000000u; // flag: lives in env->synth_names!
                sr.name_len  = (uint32_t)npos;
                sr.type_id   = decl_tid;
                sr.kind      = SYM_VAR;
                sr.linkage   = LINK_STATIC;
                sr.is_defined = 1;

                if (has_init) {
                    uint32_t sec_off_t = tag_cur_off(dattr.sec_off);
                    uint8_t ssec = (dattr.sec_len > 0)
                        ? tu_get_or_add_custom_sec(*env, cur.src, sec_off_t, dattr.sec_len, false, (dflags & SF_CONST) != 0, false, al)
                        : SEC_DATA;
                    uint32_t doff = tu_alloc_data(*env, sz, al);
                    for (uint32_t z = 0; z < sz && doff + z < env->data_cap; z++) env->data[doff + z] = 0;
                    // Register symbol & local BEFORE emit_global_init so self-referential initializers
                    // (e.g. `LIST_HEAD_INIT(fn##_na.list)` in `register_nmi_handler`) resolve to `sym_idx`!
                    sr.section = ssec;
                    sr.val = (int64_t)doff;
                    uint32_t sym_idx = atomicAdd(&env->num_syms, 1u);
                    if (sym_idx < env->max_syms) env->syms[sym_idx] = sr;
                    if (ssec >= SEC_FIRST_CUSTOM && env->cdata_items) {
                        uint32_t ci = atomicAdd(&env->num_cdata_items, 1u);
                        if (ci < env->max_cdata_items) env->cdata_items[ci] = {sym_idx, doff, sz, al, 0, (uint8_t)(ssec - SEC_FIRST_CUSTOM), {0,0,0}};
                    }
                    add_local(nh, no, nl, decl_tid, (int32_t)sym_idx, 1);
                    bool deferred_init = false;
                    if (d_def_static && d_def_static_cnt && num_ltypedefs == 0 && cur.ts->d_match &&
                        cur.kind() == TK_LBRACE && env->types[decl_tid].kind == TY_ARRAY) {
                        const TypeRec& dat = env->types[decl_tid];
                        const TypeRec& det = env->types[dat.base];
                        bool d_fp = (det.kind == TY_F32 || det.kind == TY_F64);
                        uint32_t drb = __ldg(cur.ts->d_match + cur.pos);
                        if ((d_fp || (ty_is_int(det) && (det.size == 1 || det.size == 2 || det.size == 4 || det.size == 8))) &&
                            drb != UINT32_MAX && drb < cur.end && (drb - cur.pos) >= 8192u) {
                            uint32_t di = atomicAdd(d_def_static_cnt, 1u);
                            if (di < DEF_STATIC_CAP) {
                                uint8_t is_pch_ts = (pch_ts && cur.ts == pch_ts) ? 1u : 0u;
                                d_def_static[di] = { tu_id, doff, decl_tid, cur.pos, drb, dat.array_len, is_pch_ts, ssec, 0u };
                                cur.pos = drb + 1u;
                                deferred_init = true;
                            }
                        }
                    }
                    if (!deferred_init) {
                        uint32_t save_init_p = cur.pos;
                        if (!try_emit_static_int_array_fast(doff, decl_tid)) {
                            cur.pos = save_init_p;
                            for (uint32_t z = 0; z < sz && doff + z < env->data_cap; z++) env->data[doff + z] = 0;
                            LocalTypedefTable lt_g = get_ltabs();
                            emit_global_init(cur, *env, doff, decl_tid, 0, ssec, &lt_g);
                        }
                    }
                } else {
                    uint32_t sec_off_t = tag_cur_off(dattr.sec_off);
                    uint8_t ssec = (dattr.sec_len > 0)
                        ? tu_get_or_add_custom_sec(*env, cur.src, sec_off_t, dattr.sec_len, false, (dflags & SF_CONST) != 0, true, al)
                        : SEC_BSS;
                    sr.section = ssec;
                    if (ssec >= SEC_FIRST_CUSTOM) sr.val = 0LL;
                    else if (ssec == SEC_DATA) sr.val = (int64_t)tu_alloc_data(*env, sz, al);
                    else if (ssec == SEC_RODATA) sr.val = (int64_t)tu_alloc_rodata(*env, sz, al);
                    else sr.val = (int64_t)tu_alloc_bss(*env, sz, al);
                    uint32_t sym_idx = atomicAdd(&env->num_syms, 1u);
                    if (sym_idx < env->max_syms) env->syms[sym_idx] = sr;
                    if (ssec >= SEC_FIRST_CUSTOM && env->cdata_items) {
                        uint32_t ci = atomicAdd(&env->num_cdata_items, 1u);
                        if (ci < env->max_cdata_items) env->cdata_items[ci] = {sym_idx, UINT32_MAX, sz, al, 0, (uint8_t)(ssec - SEC_FIRST_CUSTOM), {0,0,0}};
                    }
                    add_local(nh, no, nl, decl_tid, (int32_t)sym_idx, 1);
                }
            } else {
                // Normal stack local variable
                bool has_init = cur.match(TK_ASSIGN);
                if (has_init && env->types[decl_tid].kind == TY_ARRAY && !env->types[decl_tid].is_complete) {
                    uint32_t cnt = count_init_array_len(cur, *env);
                    decl_tid = tu_make_array(*env, env->types[decl_tid].base, cnt, true);
                }
                const TypeRec& vt = env->types[decl_tid];
                uint32_t al = (dalign > vt.align) ? dalign : (vt.align ? vt.align : 8);
                int32_t slot = alloc_stack(vt.size ? vt.size : 8, al);
                if (dflags & SF_VOLATILE) {
                    // Mark volatile slot as address-taken so GPU RegAlloc NEVER promotes it!
                    a.lea(R11, RBP, slot, vt.size ? vt.size : 8);
                }
                uint8_t l_kk = 0;
                int32_t l_ksym = -1;
                int64_t l_kval = 0;
                // Local explicit register variable: `register unsigned long __val_gu asm("%rdx");` (get_user/put_user!)
                if ((dflags & SF_REGISTER) && dattr.asm_len > 0) {
                    const char* rn = tu_str_ptr(*env, cur.src, dattr.asm_off);
                    uint32_t rl = dattr.asm_len;
                    if (rl > 0 && rn[0] == '%') { rn++; rl--; }
                    int8_t rr = -1;
                    if (dev_streq_cstr(rn, rl, "rax") || dev_streq_cstr(rn, rl, "eax") || dev_streq_cstr(rn, rl, "ax") || dev_streq_cstr(rn, rl, "al")) rr = RAX;
                    else if (dev_streq_cstr(rn, rl, "rcx") || dev_streq_cstr(rn, rl, "ecx") || dev_streq_cstr(rn, rl, "cx") || dev_streq_cstr(rn, rl, "cl")) rr = RCX;
                    else if (dev_streq_cstr(rn, rl, "rdx") || dev_streq_cstr(rn, rl, "edx") || dev_streq_cstr(rn, rl, "dx") || dev_streq_cstr(rn, rl, "dl")) rr = RDX;
                    else if (dev_streq_cstr(rn, rl, "rbx") || dev_streq_cstr(rn, rl, "ebx") || dev_streq_cstr(rn, rl, "bx") || dev_streq_cstr(rn, rl, "bl")) rr = RBX;
                    else if (dev_streq_cstr(rn, rl, "rsi") || dev_streq_cstr(rn, rl, "esi") || dev_streq_cstr(rn, rl, "si")) rr = RSI;
                    else if (dev_streq_cstr(rn, rl, "rdi") || dev_streq_cstr(rn, rl, "edi") || dev_streq_cstr(rn, rl, "di")) rr = RDI;
                    else if (dev_streq_cstr(rn, rl, "rsp") || dev_streq_cstr(rn, rl, "esp")) rr = RSP;
                    else if (dev_streq_cstr(rn, rl, "rbp") || dev_streq_cstr(rn, rl, "ebp")) rr = RBP;
                    else if (dev_streq_cstr(rn, rl, "r8")  || dev_streq_cstr(rn, rl, "r8d"))  rr = R8;
                    else if (dev_streq_cstr(rn, rl, "r9")  || dev_streq_cstr(rn, rl, "r9d"))  rr = R9;
                    else if (dev_streq_cstr(rn, rl, "r10") || dev_streq_cstr(rn, rl, "r10d")) rr = R10;
                    else if (dev_streq_cstr(rn, rl, "r11") || dev_streq_cstr(rn, rl, "r11d")) rr = R11;
                    else if (dev_streq_cstr(rn, rl, "r12") || dev_streq_cstr(rn, rl, "r12d")) rr = R12;
                    else if (dev_streq_cstr(rn, rl, "r13") || dev_streq_cstr(rn, rl, "r13d")) rr = R13;
                    else if (dev_streq_cstr(rn, rl, "r14") || dev_streq_cstr(rn, rl, "r14d")) rr = R14;
                    else if (dev_streq_cstr(rn, rl, "r15") || dev_streq_cstr(rn, rl, "r15d")) rr = R15;
                    if (rr >= 0) { l_kk = 3; l_ksym = (int32_t)rr; }
                }
                // GNU `__attribute__((cleanup(fn)))` (Linux 6.12 `guard()` / `scoped_guard()` / `CLASS()`!)
                if (l_kk == 0 && dattr.cleanup_len > 0) {
                    int32_t csid = tu_find_sym(*env, cur.src, env->sym_hash,
                                               dattr.cleanup_hash, cur.src + dattr.cleanup_off, dattr.cleanup_len);
                    if (csid >= 0) {
                        l_kk = 4;
                        l_ksym = csid;
                        env->syms[csid].is_referenced |= 1u;
                    }
                }
                if (l_kk == 0 && has_init && !ty_is_agg(vt) && vt.kind != TY_ARRAY && cur.kind() != TK_LBRACE) {
                    if (!is_kernel_model()) {
                        uint8_t ik0 = cur.kind();
                        uint8_t ik1 = cur.kind(1);
                        if ((ik0 == TK_INT || ik0 == TK_CHAR) && (ik1 == TK_SEMI || ik1 == TK_COMMA) &&
                            !ty_is_float(vt) && !(dflags & SF_VOLATILE)) {
                            l_kk = 1; l_kval = (int64_t)cur.tok_val();
                        }
                    } else {
                    uint32_t is = cur.pos, ie = cur.pos;
                    int pd = 0, bd = 0;
                    while (ie < cur.end) {
                        uint8_t tk = cur.kinds[ie];
                        if (tk == TK_LPAREN) pd++;
                        else if (tk == TK_RPAREN) { if (pd > 0) pd--; else break; }
                        else if (tk == TK_LBRACE) bd++;
                        else if (tk == TK_RBRACE) { if (bd > 0) bd--; else break; }
                        else if ((tk == TK_COMMA || tk == TK_SEMI) && pd == 0 && bd == 0) break;
                        ie++;
                    }
                    uint32_t gsid = 0; int64_t gadd = 0;
                    int64_t cval = 0;
                    if (!ty_is_float(vt) && !(dflags & SF_VOLATILE) && if_cond_maybe_const(is, ie) && is_range_const_bool(is, ie, cval)) {
                        l_kk = 1; l_kval = cval;
                    } else if ((vt.kind == TY_I8 || vt.kind == TY_I16 || vt.kind == TY_I32 || vt.kind == TY_I64) && !(dflags & SF_VOLATILE) &&
                               is < ie && cur.kinds[is] == TK_BUILTIN_OBJ_SIZE && is + 1 < ie && cur.kinds[is + 1] == TK_LPAREN) {
                        // `int sz = __builtin_object_size(addr, type)`: fold unknown size to -1 (type 0/1) or 0 (type 2/3)
                        // for signed integer locals (e.g. Linux `check_copy_size` eliminating `__bad_copy_from`/`__bad_copy_to`).
                        TokCursor oc{cur.ts, is + 2, ie, cur.dscr};
                        int d = 0;
                        while (oc.pos < oc.end) {
                            uint8_t tk = oc.kind();
                            if (tk == TK_LPAREN) d++;
                            else if (tk == TK_RPAREN) { if (d == 0) break; d--; }
                            else if (tk == TK_COMMA && d == 0) break;
                            oc.pos++;
                        }
                        int64_t os_type = 0;
                        if (oc.match(TK_COMMA)) os_type = parse_const_expr(oc, *env, 0);
                        l_kk = 1;
                        l_kval = (os_type & 2) ? 0LL : -1LL;
                    } else if (try_extract_global_sym_expr(is, ie, false, gsid, gadd)) {
                        l_kk = 2; l_ksym = (int32_t)gsid; l_kval = gadd;
                    }
                    }
                }
                add_local(nh, no, nl, decl_tid, slot, 0, l_kval, l_kk, l_ksym);
                if (has_init) {
                    bool fast_init_done = false;
                    if (!ty_is_agg(vt) && vt.kind != TY_ARRAY && cur.kind() != TK_LBRACE) {
                        uint32_t r_next = 0, r_tid = 0; int64_t r_iv = 0; int32_t r_slot = 0;
                        if (try_peek_imm_leaf(r_next, r_iv, r_tid)) {
                            uint8_t nk = (r_next < cur.end) ? __ldg(cur.kinds + r_next) : TK_EOF;
                            if (nk == TK_SEMI || nk == TK_COMMA) {
                                a.mov_ri64(RAX, (uint64_t)r_iv);
                                emit_cast(r_tid, decl_tid);
                                emit_store(decl_tid, RBP, slot);
                                cur.pos = r_next;
                                fast_init_done = true;
                            }
                        } else if (try_peek_local_scalar_leaf(r_next, r_slot, r_tid)) {
                            uint8_t nk = (r_next < cur.end) ? __ldg(cur.kinds + r_next) : TK_EOF;
                            if (nk == TK_SEMI || nk == TK_COMMA) {
                                emit_load(r_tid, RBP, r_slot);
                                emit_cast(r_tid, decl_tid);
                                emit_store(decl_tid, RBP, slot);
                                cur.pos = r_next;
                                fast_init_done = true;
                            }
                        }
                    }
                    if (!fast_init_done) gen_local_init(decl_tid, slot, false, depth + 1);
                }
            }
        }
        if (!cur.match(TK_COMMA)) break;
    }
    cur.match(TK_SEMI);
}

