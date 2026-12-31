#pragma once
// Included by backend/codegen/func_compiler.cuh (out-of-class template members)


// ---- Expression Parser & Codegen (Precedence Climbing!) ----
// Emit function call! `fn_val` has either callee function type or fn-ptr type;
// If `direct_sym >= 0`, emit direct `call sym@PLT`, else callee addr is pushed on stack!
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ ExprVal FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_call(uint32_t fn_tid, int32_t direct_sym, int depth) {
    // Skip calls to empty `[static inline] void foo(...) {}` (`is_inline_asm == 3`) when args have no side effects!
    // Prevents references to undefined linker symbols like `__retpoline_sites` / `__cfi_sites` passed to disabled stubs!
    if (direct_sym >= 0 && (uint32_t)direct_sym < env->num_syms &&
        env->syms[direct_sym].is_inline_asm == 3 && cur.kind() == TK_LPAREN) {
        uint32_t lp = cur.pos;
        uint32_t rp = 0;
        {
            int pd = 1; uint32_t q = lp + 1;
            while (q < cur.end && pd > 0) {
                if (cur.kinds[q] == TK_LPAREN) pd++;
                else if (cur.kinds[q] == TK_RPAREN) { pd--; if (pd == 0) { rp = q; break; } }
                q++;
            }
        }
        if (rp > lp) {
            bool pure_args = true;
            for (uint32_t ap = lp + 1; ap < rp; ap++) {
                uint8_t ak = cur.kinds[ap];
                if (ak == TK_INC || ak == TK_DEC || ak == TK_ASM || ak == TK_LBRACE ||
                    (ak >= TK_ASSIGN && ak <= TK_OR_ASSIGN)) { pure_args = false; break; }
                if (ak == TK_IDENT && ap + 1 < rp && cur.kinds[ap + 1] == TK_LPAREN) {
                    int32_t asid = tu_find_sym(*env, cur.src, env->sym_hash, cur.vals[ap], cur.src + cur.offs[ap], cur.lens[ap]);
                    if (asid < 0 || (env->syms[asid].is_inline_asm != 2 && env->syms[asid].is_inline_asm != 3)) { pure_args = false; break; }
                }
            }
            if (pure_args) {
                cur.pos = rp + 1;
                return {TID_VOID, false, 0, 0};
            }
        }
    }
    // Outlined GPU-side constant/symbol-propagating inlining for `is_inline_asm == 1` & `is_inline_asm == 4`!
    if constexpr (ENABLE_INLINE_ASM) {
        if (direct_sym >= 0 && (uint32_t)direct_sym < env->num_syms &&
            direct_sym != (int32_t)func_sym_id &&
            (env->syms[direct_sym].is_inline_asm == 1 || env->syms[direct_sym].is_inline_asm == 4) &&
            inline_depth < 8 && depth < 112) {
            ExprVal inl_res{};
            if (try_gen_call_inline(direct_sym, depth, inl_res)) return inl_res;
        }
    }
    const TypeRec& ft = env->types[fn_tid];
    uint32_t rtid = (ft.kind == TY_FUNC) ? ft.base : TID_I32;
    bool is_var = (ft.kind == TY_FUNC && ft.is_variadic != 0);
    uint32_t nparams = (ft.kind == TY_FUNC) ? ft.members_count : 0;

    bool ret_mem = (ty_is_agg(env->types[rtid]) && classify_sysv_agg(*env, rtid).n_eightbytes == 0 && env->types[rtid].size > 0);
    int32_t ret_slot = 0;
    if (ty_is_agg(env->types[rtid]) && env->types[rtid].size > 0) {
        ret_slot = alloc_stack(env->types[rtid].size, env->types[rtid].align);
    }

    // Parse and evaluate arguments right-to-left? No, evaluate left-to-right into temp stack slots
    // so nested calls inside arguments NEVER collide!
    static constexpr int MAX_CALL_ARGS = 32;
    struct ArgSlot {
        uint32_t tid;
        int32_t  rbp_off;
        uint8_t  cls_lo, cls_hi, n_eb; // for structs <= 16B
        bool     is_agg_mem;
    };
    ArgSlot args[MAX_CALL_ARGS];
    int nargs = 0;
    int32_t f_before_args = frame_used;
    bool any_arg_expr_alloc = false;

    cur.match(TK_LPAREN);
    while (cur.pos < cur.end && cur.kind() != TK_RPAREN && cur.kind() != TK_EOF) {
        uint32_t arg_before = cur.pos;
        int32_t f_pre_arg = frame_used;
        ExprVal av;
        uint8_t ak0 = cur.kind();
        uint8_t ak1 = cur.kind(1);
        bool arg_fast = false;
        if (ak1 == TK_COMMA || ak1 == TK_RPAREN) {
            if (ak0 == TK_INT) {
                uint64_t val = cur.tok_val();
                a.mov_ri64(RAX, val);
                av = {int_lit_type(val, cur.tok_flags()), false, 0, 0};
                cur.pos++; arg_fast = true;
            } else if (ak0 == TK_CHAR) {
                a.mov_ri64(RAX, cur.tok_val());
                av = {TID_I32, false, 0, 0};
                cur.pos++; arg_fast = true;
            } else if (ak0 == TK_STR) {
                uint32_t slen = 0;
                uint32_t roff = emit_string_to_rodata(cur, *env, slen);
                a.lea_rip_reloc(RAX, roff, 0, REL_RODATA);
                av = {tu_make_array(*env, TID_I8, slen, true), true, 0, 0};
                arg_fast = true;
            } else if (ak0 == TK_IDENT) {
                int32_t li = find_local(cur.tok_val(), cur.tok_str(), cur.tok_len());
                if (li >= 0) {
                    const LocalVar& lv = sc->locals[li];
                    if (lv.kind == 3) {
                        a.mov_ri64(RAX, (uint64_t)lv.enum_val);
                        av = {lv.type_id ? lv.type_id : TID_I32, false, 0, 0};
                        cur.pos++; arg_fast = true;
                    } else if (lv.kind == 0) {
                        const TypeRec& lt = env->types[lv.type_id];
                        if (!ty_is_agg(lt) && lt.kind != TY_ARRAY && lt.kind != TY_VA_LIST &&
                            lt.kind != TY_I128 && lt.kind != TY_U128 && lt.kind != TY_VOID && lt.kind != TY_FUNC) {
                            emit_load(lv.type_id, RBP, lv.rbp_off);
                            av = {lv.type_id, true, 0, 0};
                            cur.pos++; arg_fast = true;
                        }
                    }
                }
            }
        }
        if (!arg_fast) av = gen_assign(depth + 1);
        if (frame_used != f_pre_arg) any_arg_expr_alloc = true;
        uint32_t atid = ty_decay(*env, av.type_id);

        // Convert argument to parameter type (or default argument promotions for variadics!)
        if (nargs < (int)nparams) {
            uint32_t ptid = env->params[ft.members_start + nargs].type_id;
            if (!ty_is_agg(env->types[ptid]) || env->types[ptid].kind == TY_I128 || env->types[ptid].kind == TY_U128) {
                emit_cast(atid, ptid);
                atid = ptid;
            }
        } else {
            // Default argument promotions (C99 §6.5.2.2): float -> double, small ints -> int
            if (env->types[atid].kind == TY_F32) { emit_cast(atid, TID_F64); atid = TID_F64; }
            else if (ty_is_int(env->types[atid]) && env->types[atid].size < 4) {
                uint32_t p = ty_int_promote(*env, atid);
                emit_cast(atid, p);
                atid = p;
            }
        }

        if (nargs < MAX_CALL_ARGS) {
            ArgSlot& as = args[nargs++];
            as.tid = atid;
            as.cls_lo = as.cls_hi = as.n_eb = 0;
            as.is_agg_mem = false;
            if (ty_is_agg(env->types[atid])) {
                uint32_t sz = env->types[atid].size;
                as.rbp_off = alloc_stack(sz ? sz : 8, 8);
                emit_store(atid, RBP, as.rbp_off);
                SysvClass sc_cls = classify_sysv_agg(*env, atid);
                as.cls_lo = sc_cls.lo; as.cls_hi = sc_cls.hi; as.n_eb = sc_cls.n_eightbytes;
                as.is_agg_mem = (sc_cls.n_eightbytes == 0 && sz > 0);
            } else {
                as.rbp_off = alloc_stack(8, 8);
                if (ty_is_float(env->types[atid])) {
                    if (env->types[atid].kind == TY_F32) a.movss_mx(RBP, as.rbp_off, XMM0);
                    else a.movsd_mx(RBP, as.rbp_off, XMM0);
                } else {
                    a.mov_mr64(RBP, as.rbp_off, RAX);
                }
            }
        }
        if (!cur.match(TK_COMMA)) break;
        if (cur.pos == arg_before) break;
    }
    cur.match(TK_RPAREN);

    // Save indirect callee function pointer if not direct call
    int32_t fn_ptr_slot = 0;
    if (direct_sym < 0) {
        fn_ptr_slot = alloc_stack(8, 8);
        a.pop(RAX);
        a.mov_mr64(RBP, fn_ptr_slot, RAX);
    }

    // SysV AMD64 register assignment pass
    static const uint8_t GP_REGS[6] = {RDI, RSI, RDX, RCX, R8, R9};
    int gp_idx = ret_mem ? 1 : 0;
    int fp_idx = 0;
    int stack_qwords = 0;
    bool on_stack[MAX_CALL_ARGS];

    for (int i = 0; i < nargs; i++) {
        on_stack[i] = false;
        const TypeRec& at = env->types[args[i].tid];
        if (ty_is_agg(at)) {
            if (args[i].is_agg_mem) {
                on_stack[i] = true;
                stack_qwords += (int)((at.size + 7) / 8);
            } else {
                int need_gp = (args[i].cls_lo == SYSV_INT ? 1 : 0) + (args[i].n_eb == 2 && args[i].cls_hi == SYSV_INT ? 1 : 0);
                int need_fp = (args[i].cls_lo == SYSV_SSE ? 1 : 0) + (args[i].n_eb == 2 && args[i].cls_hi == SYSV_SSE ? 1 : 0);
                if (gp_idx + need_gp <= 6 && fp_idx + need_fp <= 8) {
                    gp_idx += need_gp;
                    fp_idx += need_fp;
                } else {
                    on_stack[i] = true;
                    stack_qwords += (int)((at.size + 7) / 8);
                }
            }
        } else if (ty_is_float(at)) {
            if (fp_idx < 8) fp_idx++;
            else { on_stack[i] = true; stack_qwords++; }
        } else {
            if (gp_idx < 6) gp_idx++;
            else { on_stack[i] = true; stack_qwords++; }
        }
    }

    // Dynamic 16-byte stack alignment + stack arg space!
    int32_t stack_bytes = ((stack_qwords * 8 + 15) & ~15);
    a.mov_rr64(R11, RSP);
    a.sub_ri64(RSP, 16);
    a.and_ri64(RSP, -16);
    a.mov_mr64(RSP, 0, R11); // saved original RSP at [rsp + stack_bytes]!
    if (stack_bytes > 0) a.sub_ri64(RSP, stack_bytes);

    // Populate stack arguments at [rsp + off]
    int32_t stk_off = 0;
    for (int i = 0; i < nargs; i++) {
        if (!on_stack[i]) continue;
        const TypeRec& at = env->types[args[i].tid];
        if (ty_is_agg(at)) {
            int nq = (int)((at.size + 7) / 8);
            for (int q = 0; q < nq; q++) {
                a.mov_rm64(RAX, RBP, args[i].rbp_off + q * 8);
                a.mov_mr64(RSP, stk_off + q * 8, RAX);
            }
            stk_off += nq * 8;
        } else {
            a.mov_rm64(RAX, RBP, args[i].rbp_off);
            a.mov_mr64(RSP, stk_off, RAX);
            stk_off += 8;
        }
    }

    // Populate register arguments
    gp_idx = 0;
    fp_idx = 0;
    if (ret_mem) {
        a.lea(GP_REGS[gp_idx++], RBP, ret_slot, env->types[rtid].size ? env->types[rtid].size : 8);
    }
    for (int i = 0; i < nargs; i++) {
        if (on_stack[i]) continue;
        const TypeRec& at = env->types[args[i].tid];
        if (ty_is_agg(at)) {
            if (args[i].cls_lo == SYSV_INT) a.mov_rm64(GP_REGS[gp_idx++], RBP, args[i].rbp_off);
            else if (args[i].cls_lo == SYSV_SSE) a.movsd_xm((uint8_t)fp_idx++, RBP, args[i].rbp_off);
            if (args[i].n_eb == 2) {
                if (args[i].cls_hi == SYSV_INT) a.mov_rm64(GP_REGS[gp_idx++], RBP, args[i].rbp_off + 8);
                else if (args[i].cls_hi == SYSV_SSE) a.movsd_xm((uint8_t)fp_idx++, RBP, args[i].rbp_off + 8);
            }
        } else if (ty_is_float(at)) {
            if (at.kind == TY_F32) a.movss_xm((uint8_t)fp_idx++, RBP, args[i].rbp_off);
            else a.movsd_xm((uint8_t)fp_idx++, RBP, args[i].rbp_off);
        } else {
            a.mov_rm64(GP_REGS[gp_idx++], RBP, args[i].rbp_off);
        }
    }

    // SysV AMD64 variadic rule: AL = number of XMM registers passed (0..8)
    if (is_var || nparams == 0) {
        a.mov_ri32(RAX, (uint32_t)fp_idx);
    }

    if (direct_sym >= 0) {
        a.call_sym((uint32_t)direct_sym);
    } else {
        a.mov_rm64(R10, RBP, fn_ptr_slot);
        a.call_r64(R10);
    }

    // Restore original RSP!
    if (stack_bytes > 0) a.add_ri64(RSP, stack_bytes);
    a.mov_rm64(RSP, RSP, 0);
    // Reclaim dead call-argument & fn-ptr temp slots (cuts kernel stack frame sizes ~2-3x!)
    if (!any_arg_expr_alloc && frame_used > f_before_args) frame_used = f_before_args;

    // Handle struct return values (copy from rax:rdx / xmm0:xmm1 into ret_slot and return addr in RAX!)
    if (ty_is_agg(env->types[rtid]) && env->types[rtid].size > 0) {
        if (!ret_mem) {
            SysvClass rc = classify_sysv_agg(*env, rtid);
            int gp_r = 0, fp_r = 0;
            if (rc.lo == SYSV_INT) { a.mov_mr64(RBP, ret_slot, gp_r == 0 ? RAX : RDX); gp_r++; }
            else if (rc.lo == SYSV_SSE) { a.movsd_mx(RBP, ret_slot, (uint8_t)fp_r++); }
            if (rc.n_eightbytes == 2) {
                if (rc.hi == SYSV_INT) { a.mov_mr64(RBP, ret_slot + 8, gp_r == 0 ? RAX : RDX); gp_r++; }
                else if (rc.hi == SYSV_SSE) { a.movsd_mx(RBP, ret_slot + 8, (uint8_t)fp_r++); }
            }
        }
        a.lea(RAX, RBP, ret_slot, env->types[rtid].size ? env->types[rtid].size : 8);
    } else {
        // Normalize small return types (SysV allows upper bits of RAX to be garbage for <32b returns!)
        const TypeRec& rt = env->types[rtid];
        if (rt.kind == TY_I8) a.movsx_rr8(RAX, RAX);
        else if (rt.kind == TY_U8 || rt.kind == TY_BOOL) a.movzx_rr8(RAX, RAX);
        else if (rt.kind == TY_I16) a.movsx_rr16(RAX, RAX);
        else if (rt.kind == TY_U16) a.movzx_rr16(RAX, RAX);
        else if (rt.kind == TY_I32) a.movsxd_rr(RAX, RAX);
        else if (rt.kind == TY_ENUM) {
            if (rt.size == 1) { if (rt.is_unsigned) a.movzx_rr8(RAX, RAX); else a.movsx_rr8(RAX, RAX); }
            else if (rt.size == 2) { if (rt.is_unsigned) a.movzx_rr16(RAX, RAX); else a.movsx_rr16(RAX, RAX); }
            else if (rt.size == 4) { if (rt.is_unsigned) a.mov_rr32(RAX, RAX); else a.movsxd_rr(RAX, RAX); }
        }
        else if (rt.kind == TY_U32) a.mov_rr32(RAX, RAX);
    }

    return {rtid, false, 0, 0};
}


// Evaluate lvalue address into RAX (does NOT dereference final object!)
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ ExprVal FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_addr(int depth) {
    if (depth > 128) return {TID_I32, true, 0, 0};
    uint8_t k = cur.kind();
    if (k == TK_STAR) {
        cur.pos++;
        ExprVal v = gen_unary(depth + 1);
        uint32_t dt = ty_decay(*env, v.type_id);
        uint32_t elem = (env->types[dt].kind == TY_PTR) ? env->types[dt].base : TID_I8;
        return {elem, true, 0, 0, env->types[elem].addr_space};
    }
    if (k == TK_LPAREN) {
        // GNU statement expression `({ ...; ptr; })->field` (e.g. `&PF_NO_TAIL(page, 1)->flags`!)
        if (cur.kind(1) == TK_LBRACE) {
            ExprVal v = gen_primary(depth + 1);
            v.is_lval = false; // RAX already holds the evaluated rvalue pointer, NOT ptr-to-ptr!
            return gen_postfix_addr(v, depth + 1);
        }
        // Check compound literal `(Type){ ... }` or cast `(Type)expr` vs grouped expr `(expr)`
        TokCursor probe{cur.ts, cur.pos + 1, cur.end};
        LocalTypedefTable lt = get_ltabs();
        bool probe_is_ty = is_type_start(probe, *env) ||
            (probe.kind() == TK_IDENT && lt.find(cur.ts->d_src, probe.tok_val(), probe.tok_str(), probe.tok_len()) >= 0);
        if (!probe_is_ty) {
            uint32_t save_p = cur.pos + 1;
            uint32_t save_c = a.pos;
            uint32_t save_r = a.num_relocs;
            cur.pos++;
            ExprVal v = gen_addr(depth + 1);
            if (cur.kind() != TK_RPAREN) {
                // Inner expression was a non-lvalue like `(p + 4)` or `(c ? p : q)` -> evaluate as rvalue!
                cur.pos = save_p;
                a.pos = save_c;
                a.num_relocs = save_r;
                v = gen_expr(depth + 1);
                v.is_lval = false;
            }
            cur.match(TK_RPAREN);
            return gen_postfix_addr(v, depth + 1);
        }
    }
    // Start with primary lvalue (ident / string / compound literal) then postfix `.`, `->`, `[]`
    ExprVal base = gen_primary_addr(depth + 1);
    return gen_postfix_addr(base, depth + 1);
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ ExprVal FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_primary_addr(int depth) {
    if (cur.kind() == TK_IDENT) {
        uint64_t h = cur.tok_val();
        const char* nm = cur.tok_str();
        uint32_t nl = cur.tok_len();
        cur.pos++;
        int32_t li = find_local(h, nm, nl);
        if (li >= 0) {
            LocalVar& lv = sc->locals[li];
            if (lv.kind == 0) {
                if (lv.known_kind == 1) { lv.known_kind = 0; const_memo_epoch++; } // address taken / mutated via pointer!
                uint32_t lsz = env->types[lv.type_id].size ? env->types[lv.type_id].size : 8;
                a.lea(RAX, RBP, lv.rbp_off, lsz);
                return {lv.type_id, true, 0, 0};
            } else if (lv.kind == 4) {
                // VLA: stack slot holds base pointer to VLA buffer (already a value, not ptr-to-ptr!)
                a.mov_rm64(RAX, RBP, lv.rbp_off);
                return {lv.type_id, false, 0, 0};
            } else if (lv.kind == 1) {
                emit_sym_addr(RAX, (uint32_t)lv.rbp_off);
                return {lv.type_id, true, 0, 0};
            }
        }
        uint64_t pt_sym0 = prof ? clock64() : 0ULL;
        int32_t sid = find_global_sym_cached(h, nm, nl);
        if (prof) { prof->clk_sym += (clock64() - pt_sym0); prof->cnt_sym++; }
        if (sid >= 0) {
            if (env->syms[sid].kind == SYM_FUNC && cur.kind() == TK_LPAREN) {
                ExprVal rv = gen_call(env->syms[sid].type_id, sid, depth + 1);
                rv.is_lval = false;
                return rv;
            }
            emit_sym_addr(RAX, (uint32_t)sid);
            return {env->syms[sid].type_id, true, 0, 0};
        }
        a.mov_ri64(RAX, 0);
        return {TID_I32, true, 0, 0};
    }
    if (cur.kind() == TK_STR) {
        uint32_t slen = 0;
        uint32_t roff = emit_string_to_rodata(cur, *env, slen);
        a.lea_rip_reloc(RAX, roff, 0, REL_RODATA);
        return {tu_make_array(*env, TID_I8, slen, true), true, 0, 0};
    }
    if (cur.kind() == TK_LPAREN) {
        TokCursor probe{cur.ts, cur.pos + 1, cur.end};
        LocalTypedefTable lt = get_ltabs();
        bool probe_is_ty = is_type_start(probe, *env) ||
            (probe.kind() == TK_IDENT && lt.find(cur.ts->d_src, probe.tok_val(), probe.tok_str(), probe.tok_len()) >= 0);
        if (probe_is_ty) {
            cur.pos++;
            uint32_t tid = parse_type_name(cur, *env, 0, &lt);
            cur.match(TK_RPAREN);
            if (cur.kind() == TK_LBRACE) {
                if (env->types[tid].kind == TY_ARRAY && !env->types[tid].is_complete) {
                    uint32_t cnt = count_init_array_len(cur, *env);
                    tid = tu_make_array(*env, env->types[tid].base, cnt, true);
                }
                int32_t slot = alloc_stack(env->types[tid].size, env->types[tid].align);
                gen_local_init(tid, slot, false, depth + 1);
                a.lea(RAX, RBP, slot, env->types[tid].size ? env->types[tid].size : 8);
                return {tid, true, 0, 0};
            }
            // Cast expression `(Type*)expr` used as base of `((Type*)expr)[i]` or `((Type*)expr)->f`!
            // RAX holds the cast pointer VALUE (NOT an lvalue pointer-to-pointer!).
            ExprVal v = gen_unary(depth + 1);
            emit_cast(ty_decay(*env, v.type_id), tid);
            return {tid, false, 0, 0};
        }
    }
    // Fallback: evaluate as value (RAX holds value, NOT address-of-pointer!)
    ExprVal fv = gen_primary(depth + 1);
    fv.is_lval = false;
    return fv;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ ExprVal FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_postfix_addr(ExprVal v, int depth) {
    while (cur.pos < cur.end) {
        uint8_t k = cur.kind();
        if (k == TK_LBRACK) {
            cur.pos++;
            bool was_ptr = (env->types[v.type_id].kind == TY_PTR);
            // If v is a pointer lvalue (not array), load pointer value first!
            if (was_ptr && v.is_lval) {
                if (v.addr_space) a.set_next_seg(v.addr_space);
                a.mov_rm64(RAX, RAX, 0);
            }
            uint32_t ptid = ty_decay(*env, v.type_id);
            uint32_t elem_tid = (env->types[ptid].kind == TY_PTR) ? env->types[ptid].base : TID_I8;
            uint8_t new_as = was_ptr ? env->types[elem_tid].addr_space : (v.addr_space ? v.addr_space : env->types[elem_tid].addr_space);
            a.push(RAX);
            ExprVal iv = gen_expr(depth + 1);
            cur.match(TK_RBRACK);
            if (ty_is_float(env->types[iv.type_id])) emit_cast(iv.type_id, TID_I64);
            uint32_t esz = env->types[elem_tid].size;
            if (esz > 1) a.imul_rri64(RAX, RAX, (int32_t)esz);
            a.pop(RCX);
            a.add_rr64(RAX, RCX);
            v = {elem_tid, true, 0, 0, new_as};
        } else if (k == TK_DOT || k == TK_ARROW) {
            bool is_arrow = (k == TK_ARROW);
            cur.pos++;
            uint8_t new_as = v.addr_space;
            if (is_arrow) {
                if (v.is_lval && env->types[v.type_id].kind == TY_PTR) {
                    if (v.addr_space) a.set_next_seg(v.addr_space);
                    a.mov_rm64(RAX, RAX, 0);
                }
                uint32_t dt = ty_decay(*env, v.type_id);
                if (env->types[dt].kind == TY_PTR) v.type_id = env->types[dt].base;
                new_as = env->types[v.type_id].addr_space;
            }
            FieldRec f{}; uint32_t ex = 0;
            if (cur.kind() == TK_IDENT) {
                find_field_cached(v.type_id, cur.tok_val(), cur.tok_str(), cur.tok_len(), f, ex);
                cur.pos++;
            }
            uint32_t off = f.offset + ex;
            if (off > 0) a.add_ri64(RAX, (int32_t)off);
            if (!new_as) new_as = env->types[f.type_id].addr_space;
            v = {f.type_id, true, f.bit_offset, f.bit_width, new_as};
        } else if (k == TK_LPAREN) {
            // Function call returning struct or pointer used as base of .field or [i]!
            uint32_t ftid = v.type_id;
            if (env->types[ftid].kind == TY_PTR) {
                if (v.is_lval) a.mov_rm64(RAX, RAX, 0);
                ftid = env->types[ftid].base;
            }
            a.push(RAX);
            v = gen_call(ftid, -1, depth + 1);
        } else {
            break;
        }
    }
    return v;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ ExprVal FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_primary(int depth) {
    if (depth > 128) return {TID_I32, false, 0, 0};
    uint8_t k = cur.kind();

    if (k == TK_INT) {
        uint64_t val = cur.tok_val();
        uint16_t fl  = cur.tok_flags();
        cur.pos++;
        a.mov_ri64(RAX, val);
        uint32_t tid = TID_I32;
        bool is_u = (fl & TF_UNSIGNED) != 0;
        bool is_l = (fl & (TF_LONG | TF_LLONG)) != 0;
        if (is_l) tid = is_u ? TID_U64 : TID_I64;
        else if (is_u) tid = (val > 0xFFFFFFFFULL) ? TID_U64 : TID_U32;
        else if (val > 0x7FFFFFFFULL) tid = (val > 0xFFFFFFFFULL || !(fl & TF_HEX)) ? ((val > 0x7FFFFFFFFFFFFFFFULL) ? TID_U64 : TID_I64) : TID_U32;
        return {tid, false, 0, 0};
    }
    if (k == TK_CHAR) {
        uint64_t val = cur.tok_val();
        cur.pos++;
        a.mov_ri64(RAX, val);
        return {TID_I32, false, 0, 0};
    }
    if (k == TK_FLOAT) {
        uint64_t bits = cur.tok_val();
        uint16_t fl   = cur.tok_flags();
        cur.pos++;
        bool is_f32 = (fl & TF_FLOAT32) != 0;
        emit_float_imm(bits, is_f32);
        return {is_f32 ? TID_F32 : ((fl & TF_LDOUBLE) ? TID_F80 : TID_F64), false, 0, 0};
    }
    if (k == TK_STR) {
        uint32_t slen = 0;
        uint32_t roff = emit_string_to_rodata(cur, *env, slen);
        a.lea_rip_reloc(RAX, roff, 0, REL_RODATA);
        return {tu_make_array(*env, TID_I8, slen, true), true, 0, 0};
    }
    if (k == TK_IDENT) {
        uint64_t h = cur.tok_val();
        const char* nm = cur.tok_str();
        uint32_t nl = cur.tok_len();
        // C99 __func__ / __FUNCTION__ / __PRETTY_FUNCTION__ (hash-filtered: 0 d_src reads for 99.9% of idents!)
        constexpr uint64_t H_FUNC   = fnv1a_cstr("__func__");
        constexpr uint64_t H_FN     = fnv1a_cstr("__FUNCTION__");
        constexpr uint64_t H_PFN    = fnv1a_cstr("__PRETTY_FUNCTION__");
        if ((h == H_FUNC && nl == 8 && dev_streq_cstr(nm, 8, "__func__")) ||
            (h == H_FN && nl == 12 && dev_streq_cstr(nm, 12, "__FUNCTION__")) ||
            (h == H_PFN && nl == 19 && dev_streq_cstr(nm, 19, "__PRETTY_FUNCTION__"))) {
            cur.pos++;
            const SymRec& fs = env->syms[func_sym_id];
            const char* fnm_p = tu_str_ptr(*env, cur.ts->d_src, fs.name_off);
            uint32_t roff = tu_alloc_rodata(*env, fs.name_len + 1, 1);
            for (uint32_t i = 0; i < fs.name_len && roff + i < env->rodata_cap; i++)
                env->rodata[roff + i] = (uint8_t)fnm_p[i];
            if (roff + fs.name_len < env->rodata_cap) env->rodata[roff + fs.name_len] = 0;
            a.lea_rip_reloc(RAX, roff, 0, REL_RODATA);
            return {tu_make_array(*env, TID_I8, fs.name_len + 1, true), true, 0, 0};
        }
        cur.pos++;

        int32_t li = find_local(h, nm, nl);
        if (li >= 0) {
            const LocalVar& lv = sc->locals[li];
            if (lv.kind == 3) { // local enumval
                a.mov_ri64(RAX, (uint64_t)lv.enum_val);
                return {lv.type_id ? lv.type_id : TID_I32, false, 0, 0};
            }
            if (lv.kind == 4) { // VLA
                a.mov_rm64(RAX, RBP, lv.rbp_off);
                return {lv.type_id, true, 0, 0};
            }
            if (lv.kind == 1) { // static local
                emit_sym_addr(RAX, (uint32_t)lv.rbp_off);
                if (env->types[lv.type_id].kind != TY_ARRAY && !ty_is_agg(env->types[lv.type_id]) && env->types[lv.type_id].kind != TY_VA_LIST) {
                    emit_load(lv.type_id, RAX, 0);
                }
                return {lv.type_id, true, 0, 0};
            }
            // Stack local
            if (env->types[lv.type_id].kind == TY_ARRAY || ty_is_agg(env->types[lv.type_id]) || env->types[lv.type_id].kind == TY_VA_LIST) {
                uint32_t lsz = env->types[lv.type_id].size ? env->types[lv.type_id].size : 8;
                a.lea(RAX, RBP, lv.rbp_off, lsz);
            } else {
                emit_load(lv.type_id, RBP, lv.rbp_off);
            }
            return {lv.type_id, true, 0, 0};
        }

        uint64_t pt_sym0 = prof ? clock64() : 0ULL;
        int32_t sid = find_global_sym_cached(h, nm, nl);
        if (prof) { prof->clk_sym += (clock64() - pt_sym0); prof->cnt_sym++; }
        if (sid >= 0) {
            const SymRec& sr = env->syms[sid];
            if (sr.kind == SYM_ENUMVAL) {
                a.mov_ri64(RAX, (uint64_t)sr.val);
                return {TID_I32, false, 0, 0};
            }
            if (sr.kind == SYM_FUNC) {
                // Direct call fast-path if followed immediately by '('!
                if (cur.kind() == TK_LPAREN) {
                    return gen_call(sr.type_id, sid, depth + 1);
                }
                emit_sym_addr(RAX, (uint32_t)sid);
                return {sr.type_id, false, 0, 0};
            }
            // Global register variable (e.g. `register unsigned long current_stack_pointer asm("rsp");`)
            if (sr.section == SEC_REGVAR) {
                uint8_t rr = RSP;
                if (sr.asm_name_len > 0) {
                    const char* rn = tu_str_ptr(*env, cur.src, sr.asm_name_off);
                    uint32_t rl = sr.asm_name_len;
                    if (rl > 0 && rn[0] == '%') { rn++; rl--; }
                    if (dev_streq_cstr(rn, rl, "rsp") || dev_streq_cstr(rn, rl, "esp")) rr = RSP;
                    else if (dev_streq_cstr(rn, rl, "rbp") || dev_streq_cstr(rn, rl, "ebp")) rr = RBP;
                    else if (dev_streq_cstr(rn, rl, "rbx") || dev_streq_cstr(rn, rl, "ebx")) rr = RBX;
                }
                a.mov_rr64(RAX, rr);
                return {sr.type_id, false, 0, 0};
            }
            // Global variable
            emit_sym_addr(RAX, (uint32_t)sid);
            if (env->types[sr.type_id].kind != TY_ARRAY && !ty_is_agg(env->types[sr.type_id]) && env->types[sr.type_id].kind != TY_VA_LIST) {
                emit_load(sr.type_id, RAX, 0);
            }
            return {sr.type_id, true, 0, 0};
        }

        // Implicit external function call (C89/legacy compatibility)
        if (cur.kind() == TK_LPAREN) {
            SymRec sr{};
            sr.name_hash = h; sr.name_off = tag_cur_off(cur.ts->d_off[cur.pos - 1]); sr.name_len = nl;
            TypeRec ft{}; ft.kind = TY_FUNC; ft.base = TID_I32; ft.is_complete = 1; ft.size = 8; ft.align = 8;
            sr.type_id = tu_alloc_type(*env, ft);
            sr.kind = SYM_FUNC; sr.linkage = LINK_EXTERN; sr.section = SEC_UNDEF;
            sid = tu_add_sym(*env, env->sym_hash, sr);
            return gen_call(sr.type_id, sid, depth + 1);
        }
        a.mov_ri64(RAX, 0);
        return {TID_I32, false, 0, 0};
    }
    if (k == TK_LPAREN) {
        // GNU statement expression `({ ... })` (cold -> __noinline__!)
        if (cur.kind(1) == TK_LBRACE) return gen_primary_stmt_expr(depth);
        // Compound literal `(Type){ ... }`: O(1) pre-filter via d_match so 99.99% of `(` skip is_type_start!
        uint32_t rp_m = cur.ts->d_match ? __ldg(cur.ts->d_match + cur.pos) : UINT32_MAX;
        if (rp_m == UINT32_MAX || (rp_m + 1 < cur.end && __ldg(cur.kinds + rp_m + 1) == TK_LBRACE)) {
            ExprVal clv{};
            if (try_gen_primary_complit(depth, clv)) return clv;
        }
        // O(1) Memo shortcut for pure compile-time boolean parenthesized expressions (e.g. Linux REQUIRED_MASK_BIT_SET!)
        if (rp_m != UINT32_MAX && rp_m < cur.end && rp_m > cur.pos + 16u) {
            const ConstMemoEntry& m1 = sc->const_memo[memo_idx(cur.pos, rp_m + 1u)];
            if (m1.epoch == const_memo_epoch && m1.s == cur.pos && m1.e == rp_m + 1u &&
                m1.status == 1u && m1.is_bool_expr == 1u) {
                a.mov_ri32(RAX, (uint32_t)m1.val);
                cur.pos = rp_m + 1u;
                return {TID_I32, false, 0, 0};
            }
            const ConstMemoEntry& m2 = sc->const_memo[memo_idx(cur.pos + 1u, rp_m)];
            if (m2.epoch == const_memo_epoch && m2.s == cur.pos + 1u && m2.e == rp_m &&
                m2.status == 1u && m2.is_bool_expr == 1u) {
                a.mov_ri32(RAX, (uint32_t)m2.val);
                cur.pos = rp_m + 1u;
                return {TID_I32, false, 0, 0};
            }
        }
        // Peel redundant nested parentheses `((((expr))))` in 0 recursive calls
        uint32_t peeled = 1;
        cur.pos++;
        if (cur.ts->d_match && rp_m != UINT32_MAX) {
            uint32_t cur_rp = rp_m;
            while (cur.kind() == TK_LPAREN && cur.kind(1) != TK_LBRACE) {
                uint32_t inner_rp = __ldg(cur.ts->d_match + cur.pos);
                if (inner_rp + 1 == cur_rp) {
                    cur.pos++;
                    cur_rp = inner_rp;
                    peeled++;
                } else break;
            }
        }
        // Zero-recursion fast-path for parenthesized integer literal `(28)`!
        if (cur.kind() == TK_INT && cur.kind(1) == TK_RPAREN) {
            uint64_t val = cur.tok_val();
            uint16_t fl  = cur.tok_flags();
            uint32_t tid = TID_I32;
            bool is_u = (fl & TF_UNSIGNED) != 0;
            bool is_l = (fl & (TF_LONG | TF_LLONG)) != 0;
            if (is_l) tid = is_u ? TID_U64 : TID_I64;
            else if (is_u) tid = (val > 0xFFFFFFFFULL) ? TID_U64 : TID_U32;
            else if (val > 0x7FFFFFFFULL) tid = (val > 0xFFFFFFFFULL || !(fl & TF_HEX)) ? ((val > 0x7FFFFFFFFFFFFFFFULL) ? TID_U64 : TID_I64) : TID_U32;
            if ((tid == TID_I32 || tid == TID_U32) && val <= 0xFFFFFFFFULL) a.mov_ri32(RAX, (uint32_t)val);
            else a.mov_ri64(RAX, val);
            cur.pos += 1 + peeled;
            return {tid, false, 0, 0};
        }
        ExprVal v = gen_expr(depth + 1);
        for (uint32_t pi = 0; pi < peeled; pi++) cur.match(TK_RPAREN);
        return v;
    }

    // Cold compiler builtins -> separated into __noinline__ helper so gen_primary fits in L1 I-cache!
    return gen_primary_builtin(k, depth);
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ ExprVal FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_postfix(int depth) {
    // Arch E Fast-Path: direct stack-local scalar `i++` / `i--` (ZERO IR_LEA, ZERO PUSH/POP -> unblocks RegAlloc!)
    if (cur.kind() == TK_IDENT && (cur.kind(1) == TK_INC || cur.kind(1) == TK_DEC)) {
        int32_t li = find_local(cur.tok_val(), cur.tok_str(), cur.tok_len());
        if (li >= 0 && sc->locals[li].kind == 0) {
            uint32_t ltid = sc->locals[li].type_id;
            const TypeRec& lt = env->types[ltid];
            if (!ty_is_agg(lt) && lt.kind != TY_ARRAY && lt.kind != TY_VA_LIST &&
                lt.kind != TY_FUNC && lt.kind != TY_VOID && !ty_is_float(lt)) {
                if (sc->locals[li].known_kind == 1) { sc->locals[li].known_kind = 0; const_memo_epoch++; }
                bool is_inc = (cur.kind(1) == TK_INC);
                int32_t slot = sc->locals[li].rbp_off;
                cur.pos += 2;
                emit_load(ltid, RBP, slot);
                a.mov_rr64(R11, RAX); // preserve old value in R11 (no stack push/pop!)
                int64_t step = (lt.kind == TY_PTR) ? (int64_t)(env->types[lt.base].size ? env->types[lt.base].size : 1) : 1;
                if (!is_inc) step = -step;
                a.add_ri64(RAX, (int32_t)step);
                emit_cast(TID_I64, ltid);
                emit_store(ltid, RBP, slot);
                a.mov_rr64(RAX, R11); // return old value!
                ExprVal v = {ltid, false, 0, 0};
                // Continue postfix loop if followed by `[i]` or `->f` (e.g. `*p++` or `p++[0]`)!
                uint8_t nk = cur.kind();
                if (nk != TK_LBRACK && nk != TK_DOT && nk != TK_ARROW && nk != TK_LPAREN) return v;
                // Fall into postfix loop with v!
                uint32_t save_pos = cur.pos, save_code = a.pos, save_rel = a.num_relocs;
                (void)save_pos; (void)save_code; (void)save_rel;
                while (cur.pos < cur.end) {
                    uint8_t k2 = cur.kind();
                    if (k2 == TK_LBRACK) {
                        cur.pos++;
                        bool was_ptr = (env->types[v.type_id].kind == TY_PTR);
                        uint32_t ptid = ty_decay(*env, v.type_id);
                        uint32_t elem_tid = (env->types[ptid].kind == TY_PTR) ? env->types[ptid].base : TID_I8;
                        uint8_t new_as = was_ptr ? env->types[elem_tid].addr_space : (v.addr_space ? v.addr_space : env->types[elem_tid].addr_space);
                        a.push(RAX);
                        ExprVal iv = gen_expr(depth + 1);
                        cur.match(TK_RBRACK);
                        if (ty_is_float(env->types[iv.type_id])) emit_cast(iv.type_id, TID_I64);
                        uint32_t esz = env->types[elem_tid].size;
                        if (esz > 1) a.imul_rri64(RAX, RAX, (int32_t)esz);
                        a.pop(RCX);
                        a.add_rr64(RAX, RCX);
                        if (env->types[elem_tid].kind != TY_ARRAY && !ty_is_agg(env->types[elem_tid])) emit_load(elem_tid, RAX, 0, new_as);
                        v = {elem_tid, true, 0, 0, new_as};
                    } else if (k2 == TK_ARROW) {
                        cur.pos++;
                        uint32_t dt = ty_decay(*env, v.type_id);
                        if (env->types[dt].kind == TY_PTR) v.type_id = env->types[dt].base;
                        uint8_t new_as = env->types[v.type_id].addr_space;
                        FieldRec f{}; uint32_t ex = 0;
                        if (cur.kind() == TK_IDENT) {
                            find_field_cached(v.type_id, cur.tok_val(), cur.tok_str(), cur.tok_len(), f, ex);
                            cur.pos++;
                        }
                        uint32_t off = f.offset + ex;
                        if (off > 0) a.add_ri64(RAX, (int32_t)off);
                        if (!new_as) new_as = env->types[f.type_id].addr_space;
                        if (env->types[f.type_id].kind != TY_ARRAY && !ty_is_agg(env->types[f.type_id])) {
                            emit_load(f.type_id, RAX, 0, new_as);
                            if (f.bit_width > 0) emit_bitfield_extract(f.type_id, f.bit_offset, f.bit_width);
                        }
                        v = {f.type_id, true, f.bit_offset, f.bit_width, new_as};
                    } else break;
                }
                return v;
            }
        }
    }

    uint32_t save_pos = cur.pos;
    uint32_t save_code = a.pos;
    uint32_t save_rel = a.num_relocs;

    ExprVal v = gen_primary(depth + 1);

    while (cur.pos < cur.end) {
        uint8_t k = cur.kind();
        if (k == TK_LBRACK) {
            cur.pos++;
            bool was_ptr = (env->types[v.type_id].kind == TY_PTR);
            uint32_t ptid = ty_decay(*env, v.type_id);
            uint32_t elem_tid = (env->types[ptid].kind == TY_PTR) ? env->types[ptid].base : TID_I8;
            uint8_t new_as = was_ptr ? env->types[elem_tid].addr_space : (v.addr_space ? v.addr_space : env->types[elem_tid].addr_space);
            a.push(RAX);
            ExprVal iv = gen_expr(depth + 1);
            cur.match(TK_RBRACK);
            if (ty_is_float(env->types[iv.type_id])) emit_cast(iv.type_id, TID_I64);
            // Handle reversed `idx[ptr]` too!
            if (env->types[v.type_id].kind != TY_PTR && env->types[v.type_id].kind != TY_ARRAY &&
                (env->types[iv.type_id].kind == TY_PTR || env->types[iv.type_id].kind == TY_ARRAY)) {
                uint32_t dt = ty_decay(*env, iv.type_id);
                elem_tid = env->types[dt].base;
                new_as = env->types[elem_tid].addr_space;
                uint32_t esz = env->types[elem_tid].size;
                a.pop(RCX);
                if (esz > 1) a.imul_rri64(RCX, RCX, (int32_t)esz);
                a.add_rr64(RAX, RCX);
            } else {
                uint32_t esz = env->types[elem_tid].size;
                if (esz > 1) a.imul_rri64(RAX, RAX, (int32_t)esz);
                a.pop(RCX);
                a.add_rr64(RAX, RCX);
            }
            if (env->types[elem_tid].kind != TY_ARRAY && !ty_is_agg(env->types[elem_tid])) {
                emit_load(elem_tid, RAX, 0, new_as);
            }
            v = {elem_tid, true, 0, 0, new_as};
        } else if (k == TK_DOT || k == TK_ARROW) {
            bool is_arrow = (k == TK_ARROW);
            cur.pos++;
            uint8_t new_as = v.addr_space;
            if (is_arrow) {
                uint32_t dt = ty_decay(*env, v.type_id);
                if (env->types[dt].kind == TY_PTR) v.type_id = env->types[dt].base;
                new_as = env->types[v.type_id].addr_space;
            }
            FieldRec f{}; uint32_t ex = 0;
            if (cur.kind() == TK_IDENT) {
                find_field_cached(v.type_id, cur.tok_val(), cur.tok_str(), cur.tok_len(), f, ex);
                cur.pos++;
            }
            uint32_t off = f.offset + ex;
            if (off > 0) a.add_ri64(RAX, (int32_t)off);
            if (!new_as) new_as = env->types[f.type_id].addr_space;
            if (env->types[f.type_id].kind != TY_ARRAY && !ty_is_agg(env->types[f.type_id])) {
                emit_load(f.type_id, RAX, 0, new_as);
                if (f.bit_width > 0) emit_bitfield_extract(f.type_id, f.bit_offset, f.bit_width);
            }
            v = {f.type_id, true, f.bit_offset, f.bit_width, new_as};
        } else if (k == TK_LPAREN) {
            // Indirect call (function pointer or computed callee in RAX)
            uint32_t ftid = v.type_id;
            if (env->types[ftid].kind == TY_PTR) ftid = env->types[ftid].base;
            a.push(RAX);
            v = gen_call(ftid, -1, depth + 1);
        } else if (k == TK_INC || k == TK_DEC) {
            bool is_inc = (k == TK_INC);
            ExprVal lv = v;
            const TypeRec& vt_inc = env->types[v.type_id];
            bool popped_addr = (v.is_lval && v.bit_width == 0 &&
                                !ty_is_agg(vt_inc) && vt_inc.kind != TY_ARRAY &&
                                vt_inc.kind != TY_VA_LIST && vt_inc.kind != TY_FUNC &&
                                a.try_pop_rax_load(save_code));
            if (!popped_addr) {
                // Fallback: re-evaluate lvalue address cleanly by rewinding to save_pos!
                cur.pos = save_pos;
                a.pos = save_code;
                a.num_relocs = save_rel;
                lv = gen_addr(depth + 1);
            }
            cur.pos++; // consume ++/--
            a.push(RAX); // save lvalue address
            if (ty_is_float(env->types[lv.type_id])) {
                emit_load(lv.type_id, RAX, 0);
                a.movsd_rr(XMM2, XMM0); // old value
                emit_float_imm(0x3FF0000000000000ULL, env->types[lv.type_id].kind == TY_F32); // 1.0 in XMM0
                if (env->types[lv.type_id].kind == TY_F32) {
                    a.movss_rr(XMM1, XMM0); a.movss_rr(XMM0, XMM2);
                    if (is_inc) a.addss(XMM0, XMM1); else a.subss(XMM0, XMM1);
                } else {
                    a.movsd_rr(XMM1, XMM0); a.movsd_rr(XMM0, XMM2);
                    if (is_inc) a.addsd(XMM0, XMM1); else a.subsd(XMM0, XMM1);
                }
                a.pop(RCX);
                emit_store(lv.type_id, RCX, 0);
                a.movsd_rr(XMM0, XMM2); // return OLD value!
            } else {
                emit_load(lv.type_id, RAX, 0, lv.addr_space);
                if (lv.bit_width > 0) emit_bitfield_extract(lv.type_id, lv.bit_off, lv.bit_width);
                a.mov_rr64(R11, RAX); // save OLD value
                int64_t step = (env->types[lv.type_id].kind == TY_PTR) ? (int64_t)(env->types[env->types[lv.type_id].base].size ? env->types[env->types[lv.type_id].base].size : 1) : 1;
                if (!is_inc) step = -step;
                a.add_ri64(RAX, (int32_t)step);
                a.pop(RCX); // lvalue addr
                a.push(R11);
                if (lv.bit_width > 0) emit_bitfield_store(lv.type_id, RCX, lv.bit_off, lv.bit_width, lv.addr_space);
                else emit_store(lv.type_id, RCX, 0, lv.addr_space);
                a.pop(RAX); // return OLD value!
            }
            v = {lv.type_id, false, 0, 0};
            break;
        } else {
            break;
        }
    }
    return v;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ ExprVal FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::gen_unary(int depth) {
    if (depth > 128) return {TID_I32, false, 0, 0};
    uint8_t k = cur.kind();
    if (k == TK_EXTENSION) { cur.pos++; return gen_unary(depth + 1); }

    // Cast `(Type)unary` vs compound literal `(Type){...}` vs grouped expr `(expr)`
    if (k == TK_LPAREN) {
        uint8_t k1 = cur.kind(1);
        bool maybe_type = false;
        if (k1 == TK_IDENT) {
            // Fast local check: if `k1` is a local variable/enum (not typedef), it's NEVER a cast -> skip global tu_find_sym!
            int32_t li = find_local(cur.tok_val(1), cur.tok_str(1), cur.tok_len(1));
            maybe_type = (li < 0 || sc->locals[li].kind == 2);
        } else if (k1 != TK_LPAREN && k1 != TK_LBRACE && k1 != TK_INT && k1 != TK_CHAR && k1 != TK_FLOAT &&
                   k1 != TK_STR && k1 != TK_MINUS && k1 != TK_PLUS && k1 != TK_TILDE && k1 != TK_BANG &&
                   k1 != TK_STAR && k1 != TK_AMP && k1 != TK_INC && k1 != TK_DEC && k1 != TK_SIZEOF) {
            maybe_type = true;
        }
        if (maybe_type) {
            TokCursor probe{cur.ts, cur.pos + 1, cur.end};
            LocalTypedefTable lt_u = get_ltabs();
            if (is_type_start(probe, *env, &lt_u)) {
                uint32_t save = cur.pos;
                cur.pos++;
                uint32_t tid = parse_type_name(cur, *env, 0, &lt_u);
                if (cur.kind() == TK_RPAREN) {
                    cur.pos++;
                    if (cur.kind() == TK_LBRACE) {
                        // Compound literal -> handle in gen_postfix!
                        cur.pos = save;
                        return gen_postfix(depth + 1);
                    }
                    ExprVal v = gen_unary(depth + 1);
                    uint32_t from = ty_decay(*env, v.type_id);
                    emit_cast(from, tid);
                    return {tid, false, 0, 0};
                }
                cur.pos = save;
            }
        }
    }

    if (k == TK_SIZEOF || k == TK_ALIGNOF) {
        bool is_al = (k == TK_ALIGNOF);
        cur.pos++;
        uint32_t tid = TID_I32;
        if (cur.kind() == TK_LPAREN) {
            TokCursor probe{cur.ts, cur.pos + 1, cur.end};
            LocalTypedefTable lt_s = get_ltabs();
            if (is_type_start(probe, *env, &lt_s)) {
                uint32_t save = cur.pos;
                cur.pos++;
                tid = parse_type_name(cur, *env, 0, &lt_s);
                if (cur.kind() == TK_RPAREN) {
                    cur.pos++;
                    a.mov_ri64(RAX, is_al ? env->types[tid].align : env->types[tid].size);
                    return {TID_U64, false, 0, 0};
                }
                cur.pos = save;
            }
        }
        // sizeof(expr): parse expression for its type WITHOUT emitting code!
        uint32_t save_code = a.pos;
        uint32_t save_rel  = a.num_relocs;
        ExprVal v = gen_unary(depth + 1);
        a.pos = save_code;
        a.num_relocs = save_rel;
        tid = v.type_id;
        a.mov_ri64(RAX, is_al ? env->types[tid].align : env->types[tid].size);
        return {TID_U64, false, 0, 0};
    }

    if (k == TK_AMP) {
        cur.pos++;
        ExprVal lv = gen_addr(depth + 1);
        uint32_t ptid = lv.addr_space ? tu_make_ptr(*env, tu_make_addr_space(*env, lv.type_id, lv.addr_space))
                                      : tu_make_ptr(*env, lv.type_id);
        return {ptid, false, 0, 0};
    }
    if (k == TK_STAR) {
        cur.pos++;
        ExprVal v = gen_unary(depth + 1);
        uint32_t pt = ty_decay(*env, v.type_id);
        uint32_t elem = (env->types[pt].kind == TY_PTR) ? env->types[pt].base : TID_I8;
        uint8_t as = env->types[elem].addr_space;
        if (env->types[elem].kind != TY_ARRAY && !ty_is_agg(env->types[elem]) && env->types[elem].kind != TY_FUNC) {
            emit_load(elem, RAX, 0, as);
        }
        return {elem, true, 0, 0, as};
    }
    if (k == TK_PLUS) {
        cur.pos++;
        ExprVal v = gen_unary(depth + 1);
        uint32_t dt = ty_decay(*env, v.type_id);
        if (ty_is_int(env->types[dt])) { uint32_t pt = ty_int_promote(*env, dt); emit_cast(dt, pt); dt = pt; }
        return {dt, false, 0, 0};
    }
    if (k == TK_MINUS) {
        cur.pos++;
        ExprVal v = gen_unary(depth + 1);
        uint32_t dt = ty_decay(*env, v.type_id);
        if (ty_is_float(env->types[dt])) {
            a.pxor_xx(XMM1, XMM1);
            if (env->types[dt].kind == TY_F32) { a.subss(XMM1, XMM0); a.movss_rr(XMM0, XMM1); }
            else { a.subsd(XMM1, XMM0); a.movsd_rr(XMM0, XMM1); }
        } else {
            uint32_t pt = ty_int_promote(*env, dt);
            emit_cast(dt, pt);
            dt = pt;
            if (env->types[dt].size <= 4) { a.neg32(RAX); if (!env->types[dt].is_unsigned) a.movsxd_rr(RAX, RAX); }
            else a.neg64(RAX);
        }
        return {dt, false, 0, 0};
    }
    if (k == TK_TILDE) {
        cur.pos++;
        ExprVal v = gen_unary(depth + 1);
        uint32_t dt = ty_int_promote(*env, ty_decay(*env, v.type_id));
        emit_cast(v.type_id, dt);
        if (env->types[dt].size <= 4) { a.not32(RAX); if (!env->types[dt].is_unsigned) a.movsxd_rr(RAX, RAX); }
        else a.not64(RAX);
        return {dt, false, 0, 0};
    }
    if (k == TK_BANG) {
        cur.pos++;
        ExprVal v = gen_unary(depth + 1);
        uint32_t dt = ty_decay(*env, v.type_id);
        if (ty_is_float(env->types[dt])) {
            a.pxor_xx(XMM1, XMM1);
            if (env->types[dt].kind == TY_F32) a.ucomiss(XMM0, XMM1);
            else a.ucomisd(XMM0, XMM1);
            a.setcc(CC_E, RAX);
            a.setcc(CC_NP, RCX);
            a.and_rr64(RAX, RCX);
        } else {
            a.test_rr64(RAX, RAX);
            a.setcc(CC_E, RAX);
        }
        return {TID_I32, false, 0, 0};
    }
    if (k == TK_INC || k == TK_DEC) {
        bool is_inc = (k == TK_INC);
        // Arch E Fast-Path: direct stack-local scalar `++i` / `--i` (ZERO IR_LEA, ZERO PUSH/POP!)
        if (cur.kind(1) == TK_IDENT) {
            uint8_t nk = cur.kind(2);
            if (nk != TK_LBRACK && nk != TK_DOT && nk != TK_ARROW && nk != TK_LPAREN) {
                uint32_t ip = cur.pos + 1;
                int32_t li = find_local(cur.ts->d_val[ip], cur.ts->d_src + cur.ts->d_off[ip], cur.ts->d_len[ip]);
                if (li >= 0 && sc->locals[li].kind == 0) {
                    uint32_t ltid = sc->locals[li].type_id;
                    const TypeRec& lt = env->types[ltid];
                    if (!ty_is_agg(lt) && lt.kind != TY_ARRAY && lt.kind != TY_VA_LIST &&
                        lt.kind != TY_FUNC && lt.kind != TY_VOID && !ty_is_float(lt)) {
                        if (sc->locals[li].known_kind == 1) { sc->locals[li].known_kind = 0; const_memo_epoch++; }
                        int32_t slot = sc->locals[li].rbp_off;
                        cur.pos += 2;
                        emit_load(ltid, RBP, slot);
                        int64_t step = (lt.kind == TY_PTR) ? (int64_t)(env->types[lt.base].size ? env->types[lt.base].size : 1) : 1;
                        if (!is_inc) step = -step;
                        a.add_ri64(RAX, (int32_t)step);
                        emit_cast(TID_I64, ltid);
                        emit_store(ltid, RBP, slot);
                        return {ltid, false, 0, 0};
                    }
                }
            }
        }
        cur.pos++;
        ExprVal lv = gen_addr(depth + 1);
        a.push(RAX);
        if (ty_is_float(env->types[lv.type_id])) {
            emit_load(lv.type_id, RAX, 0);
            a.movsd_rr(XMM2, XMM0);
            emit_float_imm(0x3FF0000000000000ULL, env->types[lv.type_id].kind == TY_F32);
            if (env->types[lv.type_id].kind == TY_F32) {
                a.movss_rr(XMM1, XMM0); a.movss_rr(XMM0, XMM2);
                if (is_inc) a.addss(XMM0, XMM1); else a.subss(XMM0, XMM1);
            } else {
                a.movsd_rr(XMM1, XMM0); a.movsd_rr(XMM0, XMM2);
                if (is_inc) a.addsd(XMM0, XMM1); else a.subsd(XMM0, XMM1);
            }
            a.pop(RCX);
            emit_store(lv.type_id, RCX, 0);
        } else {
            emit_load(lv.type_id, RAX, 0, lv.addr_space);
            if (lv.bit_width > 0) emit_bitfield_extract(lv.type_id, lv.bit_off, lv.bit_width);
            int64_t step = (env->types[lv.type_id].kind == TY_PTR) ? (int64_t)(env->types[env->types[lv.type_id].base].size ? env->types[env->types[lv.type_id].base].size : 1) : 1;
            if (!is_inc) step = -step;
            a.add_ri64(RAX, (int32_t)step);
            emit_cast(TID_I64, lv.type_id);
            a.pop(RCX);
            if (lv.bit_width > 0) emit_bitfield_store(lv.type_id, RCX, lv.bit_off, lv.bit_width, lv.addr_space);
            else emit_store(lv.type_id, RCX, 0, lv.addr_space);
        }
        return {lv.type_id, false, 0, 0};
    }
    return gen_postfix(depth + 1);
}

