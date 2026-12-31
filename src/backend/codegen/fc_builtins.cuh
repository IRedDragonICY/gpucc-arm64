#pragma once
// Included by backend/codegen/func_compiler.cuh (out-of-class template members)


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ ExprVal FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_primary_stmt_expr(int depth) {
    cur.pos += 2;
    push_scope();
    bool saved_term = stmt_terminated;
    ExprVal last = {TID_VOID, false, 0, 0};
    while (cur.pos < cur.end && cur.kind() != TK_RBRACE && cur.kind() != TK_EOF) {
        uint32_t before = cur.pos;
        if (cur.kind() == TK_SEMI) { cur.pos++; continue; }
        while (cur.kind() == TK_IDENT && cur.kind(1) == TK_COLON) {
            uint64_t lh = cur.tok_val();
            uint32_t lo_raw = cur.tok_off(), ll = cur.tok_len();
            uint32_t lo = tag_cur_off(lo_raw);
            bool dup_lbl = false;
            for (uint32_t li = 0; li < num_labels; li++) {
                if (sc->labels[li].inline_id == cur_inline_id && sc->labels[li].hash == lh && sc->labels[li].len == ll &&
                    dev_streq(tu_str_ptr(*env, cur.src, sc->labels[li].off), sc->labels[li].len, cur.src + lo_raw, ll)) {
                    dup_lbl = true; break;
                }
            }
            if (num_labels < FC_MAX_LABELS) sc->labels[num_labels++] = {lh, lo, ll, a.pos, cur_inline_id};
            if (!dup_lbl) a.clabel(lo, ll, cur_inline_id);
            cur.pos += 2;
        }
        if (cur.kind() == TK_RBRACE || cur.kind() == TK_EOF) break;
        if (cur.kind() == TK_SEMI) { cur.pos++; continue; }
        if (is_local_or_global_type_start()) {
            gen_local_decl(depth + 1);
        } else {
            bool is_ctrl = (cur.kind() == TK_IF || cur.kind() == TK_WHILE || cur.kind() == TK_FOR ||
                            cur.kind() == TK_DO || cur.kind() == TK_SWITCH || cur.kind() == TK_RETURN ||
                            cur.kind() == TK_GOTO || cur.kind() == TK_BREAK || cur.kind() == TK_CONTINUE ||
                            cur.kind() == TK_LBRACE || cur.kind() == TK_ASM || cur.kind() == TK_STATIC_ASSERT);
            if (is_ctrl) gen_stmt(depth + 1);
            else { last = gen_expr(depth + 1); cur.match(TK_SEMI); }
        }
        if (cur.pos == before) cur.pos++;
    }
    if (scope_depth > 0 && !stmt_terminated && has_cleanup_in(sc->scope_base[scope_depth - 1])) {
        uint32_t ldt = ty_decay(*env, last.type_id);
        bool lf = ty_is_float(env->types[ldt]);
        int32_t ctmp = alloc_stack(8, 8);
        if (lf) a.movsd_mx(RBP, ctmp, XMM0); else a.mov_mr64(RBP, ctmp, RAX);
        pop_scope(true, false);
        if (lf) a.movsd_xm(XMM0, RBP, ctmp); else a.mov_rm64(RAX, RBP, ctmp);
    } else {
        bool keep_agg = (last.type_id < env->max_types) &&
                        (ty_is_agg(env->types[last.type_id]) || env->types[last.type_id].kind == TY_ARRAY);
        pop_scope(false, !keep_agg);
    }
    stmt_terminated = saved_term;
    cur.match(TK_RBRACE);
    cur.match(TK_RPAREN);
    return last;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::try_gen_primary_complit(int depth, ExprVal& out) {
    TokCursor probe{cur.ts, cur.pos + 1, cur.end};
    LocalTypedefTable lt_p = get_ltabs();
    if (!is_type_start(probe, *env, &lt_p)) return false;
    uint32_t save_p = cur.pos;
    cur.pos++;
    uint32_t tid = parse_type_name(cur, *env, 0, &lt_p);
    if (cur.kind() == TK_RPAREN && cur.kind(1) == TK_LBRACE) {
        cur.pos++; // consume ')'
        if (env->types[tid].kind == TY_ARRAY && !env->types[tid].is_complete) {
            uint32_t cnt = count_init_array_len(cur, *env);
            tid = tu_make_array(*env, env->types[tid].base, cnt, true);
        }
        int32_t slot = alloc_stack(env->types[tid].size, env->types[tid].align);
        gen_local_init(tid, slot, false, depth + 1);
        if (ty_is_agg(env->types[tid]) || env->types[tid].kind == TY_ARRAY) a.lea(RAX, RBP, slot, env->types[tid].size ? env->types[tid].size : 8);
        else emit_load(tid, RBP, slot);
        out = {tid, true, 0, 0};
        return true;
    }
    cur.pos = save_p;
    return false;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ ExprVal FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_primary_builtin(uint8_t k, int depth) {
    // ---- Compiler Builtins (va_start, va_arg, va_end, va_copy, offsetof, expect, bswap, clz, ctz, popcount) ----
    if (k == TK_BUILTIN_VA_START) {
        cur.pos++; cur.match(TK_LPAREN);
        ExprVal ap = gen_assign(depth + 1); // evaluates va_list address (decays to ptr!) in RAX
        (void)ap;
        cur.match(TK_COMMA);
        // Skip `last` parameter expression without clobbering RAX!
        int pd = 0;
        while (cur.pos < cur.end) {
            uint8_t tk = cur.kind();
            if (tk == TK_LPAREN) pd++;
            else if (tk == TK_RPAREN) { if (pd == 0) break; pd--; }
            cur.pos++;
        }
        cur.match(TK_RPAREN);
        // SysV va_list layout: { uint32 gp_offset; uint32 fp_offset; void* overflow_arg_area; void* reg_save_area; }
        a.mov_ri32(RCX, va_gp_start);
        a.mov_mr32(RAX, 0, RCX);
        a.mov_ri32(RCX, va_fp_start);
        a.mov_mr32(RAX, 4, RCX);
        a.lea(RCX, RBP, va_overflow_off);
        a.mov_mr64(RAX, 8, RCX);
        a.lea(RCX, RBP, rsa_rbp_off, 176u);
        a.mov_mr64(RAX, 16, RCX);
        return {TID_VOID, false, 0, 0};
    }
    if (k == TK_BUILTIN_VA_END) {
        cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        return {TID_VOID, false, 0, 0};
    }
    if (k == TK_BUILTIN_VA_COPY) {
        cur.pos++; cur.match(TK_LPAREN);
        gen_assign(depth + 1); // dst ptr in RAX
        a.push(RAX);
        cur.match(TK_COMMA);
        gen_assign(depth + 1); // src ptr in RAX
        a.pop(RCX);            // dst in RCX
        for (int off = 0; off < 24; off += 8) {
            a.mov_rm64(RDX, RAX, off);
            a.mov_mr64(RCX, off, RDX);
        }
        cur.match(TK_RPAREN);
        return {TID_VOID, false, 0, 0};
    }
    if (k == TK_BUILTIN_VA_ARG) {
        cur.pos++; cur.match(TK_LPAREN);
        gen_assign(depth + 1); // ap pointer in RAX
        a.push(RAX);
        cur.match(TK_COMMA);
        uint32_t vtid = parse_type_name(cur, *env, 0);
        cur.match(TK_RPAREN);
        a.pop(R10); // ap pointer in R10

        const TypeRec& vt = env->types[vtid];
        if (ty_is_float(vt)) {
            // Check fp_offset ([R10+4]) <= 160
            a.mov_rm32(RCX, R10, 4);
            a.cmp_ri32(RCX, 160);
            uint32_t j_ovf = a.jcc_rel32(CC_A);
            a.mov_rm64(RDX, R10, 16); // reg_save_area
            a.add_rr64(RDX, RCX);
            a.add_ri64(RCX, 16);
            a.mov_mr32(R10, 4, RCX);
            uint32_t j_load = a.jmp_rel32();
            a.patch_branch(j_ovf, a.pos);
            a.mov_rm64(RDX, R10, 8);  // overflow_arg_area
            a.lea(RCX, RDX, 8);
            a.mov_mr64(R10, 8, RCX);
            a.patch_branch(j_load, a.pos);
            emit_load(vtid, RDX, 0);
        } else if (!ty_is_agg(vt)) {
            // Integer/pointer: check gp_offset ([R10+0]) <= 40
            a.mov_rm32(RCX, R10, 0);
            a.cmp_ri32(RCX, 40);
            uint32_t j_ovf = a.jcc_rel32(CC_A);
            a.mov_rm64(RDX, R10, 16); // reg_save_area
            a.add_rr64(RDX, RCX);
            a.add_ri64(RCX, 8);
            a.mov_mr32(R10, 0, RCX);
            uint32_t j_load = a.jmp_rel32();
            a.patch_branch(j_ovf, a.pos);
            a.mov_rm64(RDX, R10, 8);
            a.lea(RCX, RDX, 8);
            a.mov_mr64(R10, 8, RCX);
            a.patch_branch(j_load, a.pos);
            emit_load(vtid, RDX, 0);
        } else {
            // Aggregate via overflow_arg_area (rounded to 8B)
            uint32_t step = (vt.size + 7u) & ~7u;
            a.mov_rm64(RAX, R10, 8);
            a.lea(RCX, RAX, (int32_t)step);
            a.mov_mr64(R10, 8, RCX);
        }
        return {vtid, false, 0, 0};
    }
    if (k == TK_BUILTIN_OFFSETOF) {
        cur.pos++;
        cur.match(TK_LPAREN);
        LocalTypedefTable lt = get_ltabs();
        uint32_t cur_tid = parse_type_name(cur, *env, 0, &lt);
        cur.match(TK_COMMA);
        uint64_t const_off = 0;
        bool has_dyn = false;
        while (cur.pos < cur.end && cur.kind() != TK_RPAREN) {
            if (cur.kind() == TK_DOT) cur.pos++;
            if (cur.kind() == TK_IDENT) {
                FieldRec f{}; uint32_t ex = 0;
                if (tu_find_field(*env, cur.ts->d_src, cur_tid, cur.tok_val(), cur.tok_str(), cur.tok_len(), f, ex)) {
                    const_off += (uint64_t)(f.offset + ex);
                    cur_tid = f.type_id;
                }
                cur.pos++;
            } else if (cur.kind() == TK_LBRACK) {
                cur.pos++;
                uint32_t elem_sz = 1;
                if (env->types[cur_tid].kind == TY_ARRAY) {
                    cur_tid = env->types[cur_tid].base;
                    elem_sz = env->types[cur_tid].size;
                }
                uint32_t idx_s = cur.pos, idx_e = idx_s;
                {
                    int bd = 1;
                    while (idx_e < cur.end && bd > 0) {
                        uint8_t tk = cur.kinds[idx_e];
                        if (tk == TK_LBRACK) bd++;
                        else if (tk == TK_RBRACK) { bd--; if (bd == 0) break; }
                        idx_e++;
                    }
                }
                int64_t cidx = 0;
                if (is_range_pure_const(idx_s, idx_e, cidx)) {
                    const_off += (uint64_t)(cidx * (int64_t)elem_sz);
                    cur.pos = (idx_e < cur.end) ? (idx_e + 1) : idx_e;
                } else {
                    if (has_dyn) a.push(RAX);
                    ExprVal iv = gen_expr(depth + 1);
                    cur.match(TK_RBRACK);
                    emit_cast(iv.type_id, TID_U64);
                    if (elem_sz == 0) a.mov_ri64(RAX, 0);
                    else if (elem_sz > 1) a.imul_rri64(RAX, RAX, (int32_t)elem_sz);
                    if (has_dyn) {
                        a.pop(RCX);
                        a.add_rr64(RAX, RCX);
                    }
                    has_dyn = true;
                }
            } else break;
        }
        cur.match(TK_RPAREN);
        if (!has_dyn) {
            a.mov_ri64(RAX, const_off);
        } else if (const_off != 0) {
            if (const_off <= 0x7FFFFFFFULL) a.add_ri64(RAX, (int32_t)const_off);
            else { a.mov_ri64(RCX, const_off); a.add_rr64(RAX, RCX); }
        }
        return {TID_U64, false, 0, 0};
    }
    if (k == TK_BUILTIN_EXPECT) {
        cur.pos++; cur.match(TK_LPAREN);
        ExprVal v = gen_assign(depth + 1);
        if (cur.match(TK_COMMA)) {
            a.push(RAX);
            gen_assign(depth + 1);
            a.pop(RAX);
        }
        cur.match(TK_RPAREN);
        return v;
    }
    if (k == TK_BUILTIN_CONSTANT_P) {
        cur.pos++;
        int64_t is_c = 0;
        if (cur.kind() == TK_LPAREN) {
            uint32_t arg_s = cur.pos + 1;
            cur.skip_balanced(TK_LPAREN, TK_RPAREN);
            uint32_t arg_e = (cur.pos > arg_s) ? (cur.pos - 1) : arg_s;
            int64_t dummy = 0;
            if (is_range_pure_const(arg_s, arg_e, dummy)) is_c = 1;
        }
        a.mov_ri64(RAX, (uint64_t)is_c);
        return {TID_I32, false, 0, 0};
    }
    if (k == TK_BUILTIN_CHOOSE_EXPR) {
        cur.pos++; cur.match(TK_LPAREN);
        int64_t cond = parse_const_expr(cur, *env, 0);
        cur.match(TK_COMMA);
        ExprVal res{TID_I32, false, 0, 0};
        if (cond) {
            res = gen_assign(depth + 1);
            cur.match(TK_COMMA);
            skip_dead_expr(TK_RPAREN);
        } else {
            skip_dead_expr(TK_COMMA, TK_RPAREN);
            cur.match(TK_COMMA);
            res = gen_assign(depth + 1);
        }
        cur.match(TK_RPAREN);
        return res;
    }
    if (k == TK_BUILTIN_TYPES_COMPAT) {
        cur.pos++; cur.match(TK_LPAREN);
        LocalTypedefTable lt = get_ltabs();
        uint32_t t1 = parse_type_name(cur, *env, 0, &lt);
        cur.match(TK_COMMA);
        uint32_t t2 = parse_type_name(cur, *env, 0, &lt);
        cur.match(TK_RPAREN);
        a.mov_ri64(RAX, ty_are_compatible(*env, t1, t2) ? 1ULL : 0ULL);
        return {TID_I32, false, 0, 0};
    }
    if (k == TK_GENERIC) {
        cur.pos++; cur.match(TK_LPAREN);
        // Dry-run controlling expression to get its exact decayed type with zero emitted code!
        uint32_t save_a = a.pos, save_r = a.num_relocs;
        bool save_ov = a.overflow;
        ExprVal ctrl = gen_assign(depth + 1);
        a.pos = save_a; a.num_relocs = save_r; a.overflow = save_ov;
        uint32_t ctrl_tid = ty_decay(*env, ctrl.type_id);
        cur.match(TK_COMMA);

        uint32_t matched_pos = UINT32_MAX, default_pos = UINT32_MAX;
        LocalTypedefTable lt = get_ltabs();
        while (cur.pos < cur.end && cur.kind() != TK_RPAREN) {
            bool is_def = cur.match(TK_DEFAULT);
            uint32_t cand_tid = TID_VOID;
            if (!is_def) cand_tid = parse_type_name(cur, *env, 0, &lt);
            cur.match(TK_COLON);
            uint32_t expr_pos = cur.pos;
            if (is_def) { default_pos = expr_pos; }
            else if (matched_pos == UINT32_MAX && ty_are_compatible(*env, ctrl_tid, cand_tid)) {
                matched_pos = expr_pos;
            }
            skip_dead_expr(TK_COMMA, TK_RPAREN);
            if (!cur.match(TK_COMMA)) break;
        }
        cur.match(TK_RPAREN);
        uint32_t after_generic = cur.pos;
        uint32_t pick = (matched_pos != UINT32_MAX) ? matched_pos : default_pos;
        ExprVal res{TID_I32, false, 0, 0};
        if (pick != UINT32_MAX) {
            cur.pos = pick;
            res = gen_assign(depth + 1);
        }
        cur.pos = after_generic;
        return res;
    }
    if (k == TK_BUILTIN_UNREACHABLE) {
        cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        return {TID_VOID, false, 0, 0};
    }
    if (k == TK_BUILTIN_TRAP) {
        cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        a.ud2();
        return {TID_VOID, false, 0, 0};
    }
    if (k == TK_BUILTIN_PREFETCH) {
        cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        return {TID_VOID, false, 0, 0};
    }
    if (k == TK_BUILTIN_EXTRACT_RET) {
        cur.pos++; cur.match(TK_LPAREN);
        gen_assign(depth + 1);
        cur.match(TK_RPAREN);
        return {tu_make_ptr(*env, TID_VOID), false, 0, 0};
    }
    if (k == TK_BUILTIN_FFS || k == TK_BUILTIN_FFSLL) {
        cur.pos++; cur.match(TK_LPAREN); gen_assign(depth + 1); cur.match(TK_RPAREN);
        if (k == TK_BUILTIN_FFS) a.test_rr32(RAX, RAX); else a.test_rr64(RAX, RAX);
        uint32_t jz = a.jcc_rel32(CC_E);
        if (k == TK_BUILTIN_FFS) a.bsf32(RAX, RAX); else a.bsf64(RAX, RAX);
        a.add_ri32(RAX, 1);
        uint32_t je = a.jmp_rel32();
        a.patch_branch(jz, a.pos);
        a.mov_ri32(RAX, 0);
        a.patch_branch(je, a.pos);
        return {TID_I32, false, 0, 0};
    }
    if (k == TK_BUILTIN_OBJ_SIZE) {
        cur.pos++; cur.match(TK_LPAREN);
        skip_dead_expr(TK_COMMA, TK_RPAREN);
        int64_t os_type = 0;
        if (cur.match(TK_COMMA)) os_type = parse_const_expr(cur, *env, 0);
        cur.match(TK_RPAREN);
        a.mov_ri64(RAX, (os_type & 2) ? 0ULL : ~0ULL);
        return {TID_U64, false, 0, 0};
    }
    if (k == TK_BUILTIN_RET_ADDR) {
        cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        a.mov_rm64(RAX, RBP, 8);
        return {TID_VOIDPTR, false, 0, 0};
    }
    if (k == TK_BUILTIN_FRAME_ADDR) {
        cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        a.mov_rr64(RAX, RBP);
        return {TID_VOIDPTR, false, 0, 0};
    }
    if (k == TK_BUILTIN_ALLOCA) {
        cur.pos++; cur.match(TK_LPAREN);
        ExprVal szv = gen_assign(depth + 1);
        cur.match(TK_RPAREN);
        emit_cast(ty_decay(*env, szv.type_id), TID_U64);
        a.add_ri64(RAX, 15);
        a.and_ri64(RAX, -16);
        a.sub_rr64(RSP, RAX);
        a.mov_rr64(RAX, RSP);
        return {TID_VOIDPTR, false, 0, 0};
    }
    if (k == TK_BUILTIN_MEMCPY || k == TK_BUILTIN_MEMSET || k == TK_BUILTIN_MEMMOVE ||
        k == TK_BUILTIN_MEMCMP || k == TK_BUILTIN_STRLEN) {
        cur.pos++;
        const char* fn = (k == TK_BUILTIN_MEMCPY) ? "memcpy" :
                         (k == TK_BUILTIN_MEMSET) ? "memset" :
                         (k == TK_BUILTIN_MEMMOVE) ? "memmove" :
                         (k == TK_BUILTIN_MEMCMP) ? "memcmp" : "strlen";
        uint32_t flen = (k == TK_BUILTIN_MEMMOVE) ? 7u : 6u;
        uint32_t rt = (k == TK_BUILTIN_MEMCMP) ? TID_I32 :
                      (k == TK_BUILTIN_STRLEN) ? TID_U64 : TID_VOIDPTR;
        int32_t sid = find_or_add_extern_func(fn, flen, rt);
        if (sid >= 0) return gen_call(env->syms[sid].type_id, sid, depth + 1);
        cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        return {rt, false, 0, 0};
    }
    if (k == TK_BUILTIN_ADD_OVF || k == TK_BUILTIN_SUB_OVF || k == TK_BUILTIN_MUL_OVF) {
        cur.pos++; cur.match(TK_LPAREN);
        ExprVal va = gen_assign(depth + 1);
        a.push(RAX);
        cur.match(TK_COMMA);
        ExprVal vb = gen_assign(depth + 1);
        a.push(RAX);
        cur.match(TK_COMMA);
        ExprVal vp = gen_assign(depth + 1);
        cur.match(TK_RPAREN);
        uint32_t dt = ty_decay(*env, vp.type_id);
        uint32_t res_tid = (env->types[dt].kind == TY_PTR) ? env->types[dt].base : TID_U64;
        const TypeRec& rt = env->types[res_tid];
        a.mov_rr64(R10, RAX); // res_ptr
        a.pop(R11);           // b
        a.pop(RAX);           // a
        bool is64 = (rt.size == 8);
        bool is_u = (rt.is_unsigned != 0);
        if (k == TK_BUILTIN_ADD_OVF) {
            if (is64) a.add_rr64(RAX, R11); else a.add_rr32(RAX, R11);
            a.setcc(is_u ? CC_B : CC_O, RCX);
        } else if (k == TK_BUILTIN_SUB_OVF) {
            if (is64) a.sub_rr64(RAX, R11); else a.sub_rr32(RAX, R11);
            a.setcc(is_u ? CC_B : CC_O, RCX);
        } else {
            // mul overflow: compute product (for 32/64-bit)
            if (is64) a.imul_rr64(RAX, R11); else a.imul_rr32(RAX, R11);
            a.setcc(CC_O, RCX);
        }
        emit_store(res_tid, R10, 0);
        a.mov_rr64(RAX, RCX);
        return {TID_BOOL, false, 0, 0};
    }
    if (k == TK_BUILTIN_BSWAP16 || k == TK_BUILTIN_BSWAP32 || k == TK_BUILTIN_BSWAP64) {
        cur.pos++; cur.match(TK_LPAREN);
        gen_assign(depth + 1);
        cur.match(TK_RPAREN);
        if (k == TK_BUILTIN_BSWAP16) {
            a.mov_rr32(RCX, RAX); a.shr_i64(RAX, 8); a.and_ri64(RAX, 0xFF);
            a.shl_i64(RCX, 8); a.and_ri64(RCX, 0xFF00); a.or_rr64(RAX, RCX);
            return {TID_U16, false, 0, 0};
        } else if (k == TK_BUILTIN_BSWAP32) {
            a.bswap32(RAX); return {TID_U32, false, 0, 0};
        } else {
            a.bswap64(RAX); return {TID_U64, false, 0, 0};
        }
    }
    if (k == TK_BUILTIN_CLZ || k == TK_BUILTIN_CLZLL) {
        cur.pos++; cur.match(TK_LPAREN); gen_assign(depth + 1); cur.match(TK_RPAREN);
        if (k == TK_BUILTIN_CLZ) { a.bsr32(RAX, RAX); a.xor_ri64(RAX, 31); }
        else { a.bsr64(RAX, RAX); a.xor_ri64(RAX, 63); }
        return {TID_I32, false, 0, 0};
    }
    if (k == TK_BUILTIN_CTZ || k == TK_BUILTIN_CTZLL) {
        cur.pos++; cur.match(TK_LPAREN); gen_assign(depth + 1); cur.match(TK_RPAREN);
        if (k == TK_BUILTIN_CTZ) a.bsf32(RAX, RAX); else a.bsf64(RAX, RAX);
        return {TID_I32, false, 0, 0};
    }
    if (k == TK_BUILTIN_POPCOUNT || k == TK_BUILTIN_POPCOUNTLL) {
        cur.pos++; cur.match(TK_LPAREN); gen_assign(depth + 1); cur.match(TK_RPAREN);
        if (k == TK_BUILTIN_POPCOUNT) a.popcnt32(RAX, RAX); else a.popcnt64(RAX, RAX);
        return {TID_I32, false, 0, 0};
    }
    if (k == TK_BUILTIN_INF) {
        cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        emit_float_imm(0x7FF0000000000000ULL, false);
        return {TID_F64, false, 0, 0};
    }
    if (k == TK_BUILTIN_NAN) {
        cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        emit_float_imm(0x7FF8000000000000ULL, false);
        return {TID_F64, false, 0, 0};
    }

    return {TID_I32, false, 0, 0};
}

