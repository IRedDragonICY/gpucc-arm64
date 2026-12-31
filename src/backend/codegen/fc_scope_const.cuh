#pragma once
// Included by backend/codegen/func_compiler.cuh (out-of-class template members)

template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __forceinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::is_kernel_model() const {
    if constexpr (!KERNEL_MODEL) return false;
    return (env->compile_flags & CF_KERNEL_MODEL) != 0;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __forceinline__ uint32_t FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::memo_idx(uint32_t s, uint32_t e) const {
    return ((s * 2654435761u) ^ (e * 40503u)) & 255u;
}

template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __forceinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::bump_const_memo() {
    const_memo_epoch++;
}

template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __forceinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::register_const_local(uint32_t idx) {
    has_any_const_local = true;
    const_local_gen++;
    const_memo_epoch++;
    const_local_bloom |= (1ULL << (sc->locals[idx].name_hash & 63u));
    if (num_const_locals < 64u) sc->const_local_list[num_const_locals++] = (uint16_t)idx;
    else num_const_locals = 65u; // overflow sentinel -> scan locals[]
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::invalidate_mutated_locals(uint32_t s, uint32_t e) {
    if (!has_any_const_local || num_locals == 0 || s >= e) return;
    uint64_t pt0 = prof ? clock64() : 0ULL;
    // Fast O(k) invalidation in non-kernel C99 builds (C99 doesn't rely on cross-loop mutable local const folding!)
    if (!is_kernel_model()) {
        if (num_const_locals <= 64u) {
            for (uint32_t i = 0; i < num_const_locals; i++) {
                uint32_t li = sc->const_local_list[i];
                if (li < num_locals && sc->locals[li].known_kind == 1) sc->locals[li].known_kind = 0;
            }
        } else {
            for (uint32_t i = 0; i < num_locals; i++) {
                if (sc->locals[i].known_kind == 1) sc->locals[i].known_kind = 0;
            }
        }
        num_const_locals = 0;
        has_any_const_local = false;
        const_local_bloom = 0ULL;
        const_memo_epoch++;
        if (prof) { prof->clk_inval += (clock64() - pt0); prof->cnt_inval++; }
        return;
    }
    if constexpr (KERNEL_MODEL) {
    // Kernel mode: verify at least one known_kind==1 local is still live + build 64-bit hash bloom filter!
    bool any_k1 = false;
    uint64_t cl_bloom = 0ULL;
    if (num_const_locals <= 64u) {
        uint32_t w = 0;
        for (uint32_t i = 0; i < num_const_locals; i++) {
            uint32_t li = sc->const_local_list[i];
            if (li < num_locals && sc->locals[li].known_kind == 1) {
                sc->const_local_list[w++] = (uint16_t)li;
                cl_bloom |= (1ULL << (sc->locals[li].name_hash & 63u));
                any_k1 = true;
            }
        }
        num_const_locals = w;
    } else {
        for (uint32_t i = 0; i < num_locals; i++) {
            if (sc->locals[i].known_kind == 1) {
                cl_bloom |= (1ULL << (sc->locals[i].name_hash & 63u));
                any_k1 = true;
            }
        }
    }
    if (!any_k1) {
        has_any_const_local = false;
        if (prof) { prof->clk_inval += (clock64() - pt0); prof->cnt_inval++; }
        return;
    }
    // Amortized O(N) scan: skip tokens already scanned for this exact const_local_gen!
    uint32_t lim = (e - s > 4096u) ? (s + 4096u) : e;
    uint32_t scan_s = s;
    if (last_inval_gen == const_local_gen && last_inval_end > s) {
        if (last_inval_end >= lim) {
            if (prof) { prof->clk_inval += (clock64() - pt0); prof->cnt_inval++; }
            return;
        }
        scan_s = last_inval_end;
    }
    last_inval_gen = const_local_gen;
    last_inval_end = lim;
    if (prof) prof->toks_inval += (lim - scan_s);
    bool any_cleared = false;
    for (uint32_t p = scan_s; p < lim; p++) {
        if (__ldg(cur.kinds + p) == TK_IDENT) {
            uint8_t pk = (p > s) ? __ldg(cur.kinds + p - 1) : 0;
            uint8_t nk = (p + 1 < lim) ? __ldg(cur.kinds + p + 1) : 0;
            bool mut = (pk == TK_AMP || pk == TK_INC || pk == TK_DEC) ||
                       (nk == TK_INC || nk == TK_DEC || (nk >= TK_ASSIGN && nk <= TK_OR_ASSIGN));
            if (mut) {
                uint64_t vh = __ldg(cur.vals + p);
                if (((cl_bloom >> (vh & 63u)) & 1ULL) == 0ULL) continue;
                int32_t li = find_local(vh, cur.src + __ldg(cur.offs + p), __ldg(cur.lens + p));
                if (li >= 0 && sc->locals[li].known_kind == 1) {
                    sc->locals[li].known_kind = 0;
                    any_cleared = true;
                }
            }
        }
    }
    if (any_cleared) const_memo_epoch++;
    if (prof) { prof->clk_inval += (clock64() - pt0); prof->cnt_inval++; }
    }
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ inline int32_t FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::alloc_stack(uint32_t size, uint32_t align) {
    if (align < 8) align = 8;
    if (size == 0) size = 8;
    frame_used = (int32_t)(((uint32_t)frame_used + size + align - 1u) & ~(align - 1u));
    if (frame_used > max_frame_used) max_frame_used = frame_used;
    return -frame_used;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ inline uint32_t FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::tag_cur_off(uint32_t off) const {
    if (pch_ts && cur.ts == pch_ts && !(off & 0xC0000000u)) return off | 0x40000000u;
    return off;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ inline void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::add_local(uint64_t nh, uint32_t no, uint32_t nl, uint32_t tid, int32_t rbp_off, uint8_t kind, int64_t eval, uint8_t known_kind, int32_t known_sym_id) {
    if (num_locals < FC_MAX_LOCALS) {
        uint32_t idx = num_locals++;
        uint32_t b = (uint32_t)(nh & 255u);
        LocalVar& lv = sc->locals[idx];
        lv.name_hash    = nh;
        lv.name_off     = tag_cur_off(no);
        lv.name_len     = nl;
        lv.type_id      = tid;
        lv.rbp_off      = rbp_off;
        lv.kind         = kind;
        lv.known_kind   = known_kind;
        if (known_kind == 1) register_const_local(idx);
        if (kind == 0 && known_kind == 4 && known_sym_id >= 0) has_any_cleanup = true;
        lv.prev_local   = local_hash_ptr[b];
        lv.known_sym_id = known_sym_id;
        lv.enum_val     = eval;
        local_hash_ptr[b] = (int16_t)idx;
    }
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ inline bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::has_cleanup_in(uint32_t target) const {
    if (!has_any_cleanup) return false;
    for (int32_t i = (int32_t)num_locals - 1; i >= (int32_t)target; i--) {
        if (sc->locals[i].kind == 0 && sc->locals[i].known_kind == 4 && sc->locals[i].known_sym_id >= 0) return true;
    }
    return false;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_cleanups_down_to(uint32_t target) {
    for (int32_t i = (int32_t)num_locals - 1; i >= (int32_t)target; i--) {
        const LocalVar& lv = sc->locals[i];
        if (lv.kind == 0 && lv.known_kind == 4 && lv.known_sym_id >= 0) {
            uint32_t lsz = env->types[lv.type_id].size ? env->types[lv.type_id].size : 8;
            a.lea(RAX, RBP, lv.rbp_off, lsz);
            int32_t tmp = alloc_stack(8, 8);
            a.mov_mr64(RBP, tmp, RAX);
            a.mov_rr64(R11, RSP);
            a.sub_ri64(RSP, 16);
            a.and_ri64(RSP, -16);
            a.mov_mr64(RSP, 0, R11);
            a.mov_rm64(RDI, RBP, tmp);
            a.call_sym((uint32_t)lv.known_sym_id);
            a.mov_rm64(RSP, RSP, 0);
        }
    }
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ inline void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::push_scope() {
    if (scope_depth < FC_MAX_SCOPES) {
        sc->scope_base[scope_depth] = num_locals;
        sc->ltypedef_base[scope_depth] = num_ltypedefs;
        sc->scope_frame_base[scope_depth] = frame_used;
        sc->scope_label_base[scope_depth] = num_labels;
        scope_depth++;
    }
}

template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ inline void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::pop_scope(bool run_cleanups, bool reclaim_frame) {
    if (scope_depth > 0) {
        scope_depth--;
        uint32_t target = sc->scope_base[scope_depth];
        if (run_cleanups && !stmt_terminated && has_cleanup_in(target)) {
            emit_cleanups_down_to(target);
        }
        bool popped_const = false;
        while (num_locals > target) {
            num_locals--;
            if (sc->locals[num_locals].known_kind == 1) popped_const = true;
            uint32_t b = (uint32_t)(sc->locals[num_locals].name_hash & 255u);
            local_hash_ptr[b] = sc->locals[num_locals].prev_local;
        }
        if (popped_const) const_memo_epoch++;
        num_ltypedefs = sc->ltypedef_base[scope_depth];
        if (reclaim_frame && scope_depth >= 1u &&
            num_labels == sc->scope_label_base[scope_depth] &&
            frame_used > sc->scope_frame_base[scope_depth]) {
            frame_used = sc->scope_frame_base[scope_depth];
        }
    }
}

template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ inline LocalTypedefTable FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::get_ltabs() const {
    return {sc->ltypedefs, num_ltypedefs, sc->locals, local_hash_ptr, env};
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ inline int32_t FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::find_local(uint64_t h, const char* /*nm*/, uint32_t len) const {
    int32_t i = (int32_t)local_hash_ptr[(uint32_t)(h & 255u)];
    while (i >= 0) {
        const LocalVar& lv = sc->locals[i];
        if (lv.name_hash == h && lv.name_len == len) {
            return i;
        }
        i = (int32_t)lv.prev_local;
    }
    return -1;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __forceinline__ int32_t FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::find_global_sym_cached(uint64_t h, const char* nm, uint32_t nl) const {
    SymCacheEntry& ce = sym_cache_ptr[(uint32_t)h & sym_cache_mask];
    if (ce.epoch == cache_epoch && ce.sid >= 0 && ce.name_hash == h && ce.name_len == nl) return ce.sid;
    int32_t sid = tu_find_sym(*env, cur.ts->d_src, env->sym_hash, h, nm, nl);
    if (sid >= 0) { ce.name_hash = h; ce.name_len = nl; ce.sid = sid; ce.epoch = cache_epoch; }
    return sid;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __forceinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::find_field_cached(uint32_t agg_tid, uint64_t h, const char* nm, uint32_t nl,
                                                  FieldRec& out_f, uint32_t& out_ex) const {
    FieldCacheEntry& fe = field_cache_ptr[(((agg_tid * 2654435761u) ^ (uint32_t)h) & field_cache_mask)];
    if (fe.pad == cache_epoch && fe.agg_tid == agg_tid && fe.name_hash == h && fe.name_len == nl) {
        out_f = fe.field; out_ex = fe.extra_off; return true;
    }
    if (tu_find_field(*env, cur.ts->d_src, agg_tid, h, nm, nl, out_f, out_ex)) {
        fe.agg_tid = agg_tid; fe.name_len = nl; fe.extra_off = out_ex; fe.pad = cache_epoch; fe.name_hash = h; fe.field = out_f;
        return true;
    }
    return false;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ inline bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::is_local_or_global_type_start() const {
    uint8_t k0 = cur.kind();
    // O(1) fast-reject for statements that can NEVER start a local declaration!
    if (k0 == TK_IF || k0 == TK_WHILE || k0 == TK_FOR || k0 == TK_DO || k0 == TK_SWITCH ||
        k0 == TK_CASE || k0 == TK_DEFAULT || k0 == TK_RETURN || k0 == TK_GOTO || k0 == TK_BREAK ||
        k0 == TK_CONTINUE || k0 == TK_LBRACE || k0 == TK_SEMI || k0 == TK_ASM || k0 == TK_LPAREN ||
        k0 == TK_STAR || k0 == TK_INC || k0 == TK_DEC) return false;
    if (k0 == TK_IDENT) {
        uint8_t k1 = cur.kind(1);
        if (k1 == TK_ARROW || k1 == TK_DOT || k1 == TK_LBRACK || k1 == TK_COLON ||
            k1 == TK_INC || k1 == TK_DEC || (k1 >= TK_ASSIGN && k1 <= TK_OR_ASSIGN)) return false;
        if (k1 == TK_LPAREN) {
            uint8_t k2 = cur.kind(2);
            if (k2 != TK_STAR && k2 != TK_LPAREN && k2 != TK_ATTRIBUTE &&
                !(k2 == TK_IDENT && cur.kind(3) == TK_RPAREN)) return false;
        }
    }
    uint64_t pt0 = prof ? clock64() : 0ULL;
    bool res;
    if (k0 == TK_AUTO_TYPE) res = true;
    else if (k0 == TK_IDENT) {
        int32_t li = find_local(cur.tok_val(), cur.tok_str(), cur.tok_len());
        if (li >= 0) res = (sc->locals[li].kind == 2); // local typedef (shadows global!)
        else res = is_type_start(cur, *env);
    } else {
        res = is_type_start(cur, *env);
    }
    if (prof) { prof->clk_type_probe += (clock64() - pt0); prof->cnt_type_probe++; }
    return res;
}

template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __forceinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::peel_outer_parens(uint32_t& s, uint32_t& e) const {
    const uint32_t* dm = cur.ts->d_match;
    while (s + 1 < e && __ldg(cur.kinds + s) == TK_LPAREN && __ldg(cur.kinds + e - 1) == TK_RPAREN) {
        if (dm) {
            uint32_t m = __ldg(dm + s);
            if (m != UINT32_MAX) {
                if (m == e - 1) { s++; e--; continue; }
                break;
            }
        }
        int d = 0; bool encloses = true;
        for (uint32_t p = s; p < e - 1; p++) {
            uint8_t k = __ldg(cur.kinds + p);
            if (k == TK_LPAREN) d++;
            else if (k == TK_RPAREN) { d--; if (d == 0) { encloses = false; break; } }
        }
        if (encloses) { s++; e--; } else break;
    }
}


// Zero-ABI-call iterative Shunting-Yard integer constant evaluator for pure arithmetic ranges!
// Returns: 1 = evaluated cleanly (out_val set), 0 = definitely impure (runtime var/call), -1 = needs ConstEval fallback.
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ int FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::try_eval_fast_const(uint32_t s, uint32_t e, int64_t& out_val) const {
    int64_t vst[24];
    uint8_t ust[24];
    uint8_t ost[24];
    vst[0] = 0; ust[0] = 0; ost[0] = 0;
    int vsp = 0, osp = 0;
    bool expect_val = true;
    auto op_prec = [](uint8_t op) -> int {
        if (op >= 200u) return 11;
        switch (op) {
            case TK_STAR: case TK_SLASH: case TK_PERCENT: return 10;
            case TK_PLUS: case TK_MINUS:                  return 9;
            case TK_SHL:  case TK_SHR:                    return 8;
            case TK_LT: case TK_LE: case TK_GT: case TK_GE: return 7;
            case TK_EQ: case TK_NE:                       return 6;
            case TK_AMP:                                  return 5;
            case TK_CARET:                                return 4;
            case TK_PIPE:                                 return 3;
            case TK_LAND:                                 return 2;
            case TK_LOR:                                  return 1;
            default: return 0;
        }
    };
    auto apply_top = [&]() -> bool {
        uint8_t op = ost[--osp];
        if (op >= 200u) {
            if (vsp < 1) return false;
            if (op == 201u) vst[vsp - 1] = -vst[vsp - 1];
            else if (op == 202u) vst[vsp - 1] = ~vst[vsp - 1];
            else if (op == 203u) { vst[vsp - 1] = (vst[vsp - 1] == 0) ? 1 : 0; ust[vsp - 1] = 0; }
            return true;
        }
        if (vsp < 2) return false;
        int64_t r = vst[--vsp]; uint8_t ru = ust[vsp];
        int64_t l = vst[vsp - 1]; uint8_t lu = ust[vsp - 1];
        uint8_t cu = lu | ru;
        int64_t res = 0; uint8_t res_u = cu;
        switch (op) {
            case TK_PLUS:    res = l + r; break;
            case TK_MINUS:   res = l - r; break;
            case TK_STAR:    res = l * r; break;
            case TK_SLASH:   if (r == 0) return false; res = cu ? (int64_t)((uint64_t)l / (uint64_t)r) : (l / r); break;
            case TK_PERCENT: if (r == 0) return false; res = cu ? (int64_t)((uint64_t)l % (uint64_t)r) : (l % r); break;
            case TK_SHL:     res = (int64_t)((uint64_t)l << ((uint64_t)r & 63u)); res_u = lu; break;
            case TK_SHR:     res = lu ? (int64_t)((uint64_t)l >> ((uint64_t)r & 63u)) : (l >> ((uint64_t)r & 63u)); res_u = lu; break;
            case TK_AMP:     res = l & r; break;
            case TK_CARET:   res = l ^ r; break;
            case TK_PIPE:    res = l | r; break;
            case TK_EQ:      res = (l == r) ? 1 : 0; res_u = 0; break;
            case TK_NE:      res = (l != r) ? 1 : 0; res_u = 0; break;
            case TK_LT:      res = (cu ? ((uint64_t)l <  (uint64_t)r) : (l <  r)) ? 1 : 0; res_u = 0; break;
            case TK_LE:      res = (cu ? ((uint64_t)l <= (uint64_t)r) : (l <= r)) ? 1 : 0; res_u = 0; break;
            case TK_GT:      res = (cu ? ((uint64_t)l >  (uint64_t)r) : (l >  r)) ? 1 : 0; res_u = 0; break;
            case TK_GE:      res = (cu ? ((uint64_t)l >= (uint64_t)r) : (l >= r)) ? 1 : 0; res_u = 0; break;
            case TK_LAND:    res = (l != 0 && r != 0) ? 1 : 0; res_u = 0; break;
            case TK_LOR:     res = (l != 0 || r != 0) ? 1 : 0; res_u = 0; break;
            default: return false;
        }
        vst[vsp - 1] = res;
        ust[vsp - 1] = res_u;
        return true;
    };
    for (uint32_t p = s; p < e; p++) {
        uint8_t k = __ldg(cur.kinds + p);
        if (expect_val) {
            if (k == TK_INT) {
                if (vsp >= 24) return -1;
                vst[vsp] = (int64_t)__ldg(cur.vals + p);
                ust[vsp] = (__ldg(cur.ts->d_flags + p) & TF_UNSIGNED) ? 1u : 0u;
                vsp++; expect_val = false;
            } else if (k == TK_CHAR) {
                if (vsp >= 24) return -1;
                vst[vsp] = (int64_t)__ldg(cur.vals + p);
                ust[vsp] = 0u;
                vsp++; expect_val = false;
            } else if (k == TK_LPAREN) {
                if (osp >= 24) return -1;
                ost[osp++] = 0u; // OP_LPAREN
            } else if (k == TK_PLUS || k == TK_MINUS || k == TK_TILDE || k == TK_BANG) {
                if (osp >= 24) return -1;
                ost[osp++] = (k == TK_PLUS) ? 200u : (k == TK_MINUS) ? 201u : (k == TK_TILDE) ? 202u : 203u;
            } else if (k == TK_IDENT) {
                uint64_t h = __ldg(cur.vals + p);
                const char* nm = cur.src + __ldg(cur.offs + p);
                uint32_t nl = __ldg(cur.lens + p);
                int32_t li = find_local(h, nm, nl);
                if (li >= 0) {
                    const LocalVar& lv = sc->locals[li];
                    if (lv.kind == 0 && lv.known_kind == 1) {
                        if (vsp >= 24) return -1;
                        vst[vsp] = lv.enum_val;
                        ust[vsp] = env->types[lv.type_id].is_unsigned ? 1u : 0u;
                        vsp++; expect_val = false;
                    } else if (lv.kind == 3) {
                        if (vsp >= 24) return -1;
                        vst[vsp] = lv.enum_val; ust[vsp] = 0u;
                        vsp++; expect_val = false;
                    } else if (lv.kind == 2) {
                        return -1; // local typedef (possible cast)
                    } else {
                        return 0;  // runtime local variable!
                    }
                } else {
                    int32_t sid = tu_find_sym(*env, cur.src, env->sym_hash, h, nm, nl);
                    if (sid >= 0 && env->syms[sid].kind == SYM_ENUMVAL) {
                        if (vsp >= 24) return -1;
                        vst[vsp] = env->syms[sid].val; ust[vsp] = 0u;
                        vsp++; expect_val = false;
                    } else if (sid >= 0 && (env->syms[sid].kind == SYM_TYPEDEF ||
                                            (env->syms[sid].kind == SYM_FUNC && env->syms[sid].is_inline_asm == 2))) {
                        return -1; // typedef cast or const-return helper -> ConstEval fallback
                    } else {
                        return 0;  // runtime global / func / unknown!
                    }
                }
            } else if (k == TK_STR || k == TK_FLOAT || k == TK_INC || k == TK_DEC ||
                       k == TK_LBRACE || k == TK_ASM || k == TK_GENERIC || k == TK_STAR || k == TK_AMP) {
                return 0;
            } else {
                return -1; // sizeof, cast keyword, __builtin_*, etc. -> ConstEval fallback
            }
        } else {
            if (k == TK_RPAREN) {
                while (osp > 0 && ost[osp - 1] != 0u) { if (!apply_top()) return -1; }
                if (osp == 0) return -1;
                osp--; // pop OP_LPAREN
            } else {
                int pr = op_prec(k);
                if (pr > 0) {
                    while (osp > 0 && ost[osp - 1] != 0u && op_prec(ost[osp - 1]) >= pr) {
                        if (!apply_top()) return -1;
                    }
                    if (osp >= 24) return -1;
                    ost[osp++] = k;
                    expect_val = true;
                } else if (k == TK_ARROW || k == TK_DOT || k == TK_LBRACK || k == TK_LPAREN ||
                           k == TK_INC || k == TK_DEC || k == TK_COMMA ||
                           (k >= TK_ASSIGN && k <= TK_OR_ASSIGN)) {
                    return 0;
                } else {
                    return -1;
                }
            }
        }
    }
    if (expect_val) return -1;
    while (osp > 0) {
        if (ost[osp - 1] == 0u) return -1;
        if (!apply_top()) return -1;
    }
    if (vsp != 1) return -1;
    out_val = vst[0];
    return 1;
}


template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::is_range_pure_const(uint32_t s, uint32_t e, int64_t& out_val, int pdep) {
    ConstProfGuard _pg(prof);
    if (pdep > 48 || s >= e || e - s > 16384) return false;
    uint32_t orig_s = s, orig_e = e;
    if (orig_e - orig_s >= 6u) {
        const ConstMemoEntry& me = sc->const_memo[memo_idx(orig_s, orig_e)];
        if (me.epoch == const_memo_epoch && me.s == orig_s && me.e == orig_e) {
            if (me.status == 1u) { out_val = me.val; return true; }
            if (me.status == 2u || me.status == 5u) return false;
        }
    }
    // O(1) fast path for 1-token expressions
    if (e - s == 1) {
        uint8_t k0 = __ldg(cur.kinds + s);
        if (k0 == TK_INT || k0 == TK_CHAR) { out_val = (int64_t)__ldg(cur.vals + s); return true; }
        if (k0 == TK_IDENT) {
            int32_t li = find_local(__ldg(cur.vals + s), cur.src + __ldg(cur.offs + s), __ldg(cur.lens + s));
            if (li >= 0) {
                if (sc->locals[li].kind == 0 && sc->locals[li].known_kind == 1) { out_val = sc->locals[li].enum_val; return true; }
                if (sc->locals[li].kind == 3) { out_val = sc->locals[li].enum_val; return true; }
                return false;
            }
            int32_t sid = tu_find_sym(*env, cur.src, env->sym_hash, __ldg(cur.vals + s), cur.src + __ldg(cur.offs + s), __ldg(cur.lens + s));
            if (sid >= 0 && env->syms[sid].kind == SYM_ENUMVAL) { out_val = env->syms[sid].val; return true; }
            return false;
        }
        return false;
    }
    // O(1) peel outer wrapping parentheses `(...)` using d_match!
    peel_outer_parens(s, e);
    if (e - s == 1) {
        uint8_t k0 = __ldg(cur.kinds + s);
        if (k0 == TK_INT || k0 == TK_CHAR) { out_val = (int64_t)__ldg(cur.vals + s); return true; }
        if (k0 == TK_IDENT) {
            int32_t li = find_local(__ldg(cur.vals + s), cur.src + __ldg(cur.offs + s), __ldg(cur.lens + s));
            if (li >= 0) {
                if (sc->locals[li].kind == 0 && sc->locals[li].known_kind == 1) { out_val = sc->locals[li].enum_val; return true; }
                if (sc->locals[li].kind == 3) { out_val = sc->locals[li].enum_val; return true; }
                return false;
            }
            int32_t sid = tu_find_sym(*env, cur.src, env->sym_hash, __ldg(cur.vals + s), cur.src + __ldg(cur.offs + s), __ldg(cur.lens + s));
            if (sid >= 0 && env->syms[sid].kind == SYM_ENUMVAL) { out_val = env->syms[sid].val; return true; }
            return false;
        }
        return false;
    }
    auto memo_store = [&](bool ok, int64_t v, uint8_t is_b) -> bool {
        if (orig_e - orig_s >= 6u) {
            sc->const_memo[memo_idx(orig_s, orig_e)] = {orig_s, orig_e, const_memo_epoch, ok ? (uint8_t)1u : (uint8_t)2u, is_b, 0u, v};
        }
        if (s != orig_s || e != orig_e) {
            if (e - s >= 6u) {
                sc->const_memo[memo_idx(s, e)] = {s, e, const_memo_epoch, ok ? (uint8_t)1u : (uint8_t)2u, is_b, 0u, v};
            }
        }
        return ok;
    };
    const uint32_t* dm = cur.ts->d_match;
    // O(1) Fast-path for `__builtin_constant_p(arg)` (avoids full ConstEval on Linux `static_cpu_has` / `cpu_feature_enabled`!)
    if (dm && s + 3 < e && __ldg(cur.kinds + s) == TK_BUILTIN_CONSTANT_P &&
        __ldg(cur.kinds + s + 1) == TK_LPAREN && __ldg(dm + s + 1) == e - 1) {
        int64_t dummy = 0;
        out_val = is_range_pure_const(s + 2, e - 1, dummy, pdep + 1) ? 1 : 0;
        return memo_store(true, out_val, 1);
    }
    // O(1) Fast-path for Linux `BUILD_BUG_ON_ZERO(e)` = `(int)(sizeof(struct { int : (-!!(e)); }))` -> always 0!
    if (dm && e - s >= 9u) {
        uint32_t ps = s, pe = e;
        if (__ldg(cur.kinds + ps) == TK_LPAREN && __ldg(cur.kinds + ps + 1) == TK_INT_KW &&
            __ldg(cur.kinds + ps + 2) == TK_RPAREN) {
            ps += 3;
            peel_outer_parens(ps, pe);
        }
        if (pe - ps >= 8u && __ldg(cur.kinds + ps) == TK_SIZEOF &&
            __ldg(cur.kinds + ps + 1) == TK_LPAREN && __ldg(dm + ps + 1) == pe - 1 &&
            __ldg(cur.kinds + ps + 2) == TK_STRUCT && __ldg(cur.kinds + ps + 3) == TK_LBRACE) {
            uint32_t rb = __ldg(dm + ps + 3);
            if (rb == pe - 2 && __ldg(cur.kinds + ps + 4) == TK_INT_KW &&
                __ldg(cur.kinds + ps + 5) == TK_COLON && __ldg(cur.kinds + rb - 1) == TK_SEMI) {
                // Verify single unnamed bitfield (no other ';' inside `{ ... }`)
                bool single_bf = true;
                for (uint32_t q = ps + 6; q + 1 < rb; q++) {
                    uint8_t qk = __ldg(cur.kinds + q);
                    if (qk == TK_LPAREN || qk == TK_LBRACE) {
                        uint32_t m = __ldg(dm + q);
                        if (m != UINT32_MAX && m < rb) { q = m; continue; }
                    }
                    if (qk == TK_SEMI) { single_bf = false; break; }
                }
                if (single_bf) { out_val = 0; return memo_store(true, 0, 0); }
            }
        }
    }
    // Single O(top-level tokens) scan for `?:`, `||`, `&&` using O(1) d_match jumps!
    uint32_t qpos = UINT32_MAX, cpos = UINT32_MAX;
    uint32_t first_lor = UINT32_MAX, first_land = UINT32_MAX;
    {
        int pd = 0, bd = 0, sd = 0, qd = 0;
        for (uint32_t p = s; p < e; p++) {
            uint8_t k = __ldg(cur.kinds + p);
            if (k == TK_LPAREN || k == TK_LBRACE || k == TK_LBRACK) {
                if (dm) {
                    uint32_t m = __ldg(dm + p);
                    if (m != UINT32_MAX && m < e) { p = m; continue; }
                }
                if (k == TK_LPAREN) pd++; else if (k == TK_LBRACE) bd++; else sd++;
            } else if (k == TK_RPAREN) pd--;
            else if (k == TK_RBRACE) bd--;
            else if (k == TK_RBRACK) sd--;
            else if (pd == 0 && bd == 0 && sd == 0) {
                if (k == TK_COMMA) return memo_store(false, 0, 0);
                if (k == TK_QUEST) { if (qd == 0 && qpos == UINT32_MAX) qpos = p; qd++; }
                else if (k == TK_COLON && qd > 0) { qd--; if (qd == 0 && cpos == UINT32_MAX) cpos = p; }
                else if (k == TK_LOR && first_lor == UINT32_MAX) first_lor = p;
                else if (k == TK_LAND && first_land == UINT32_MAX) first_land = p;
            }
        }
    }
    // 1. Top-level ternary `C ? T : F` (ITERATIVE loop + try_eval_fast_const avoids 24-deep ABI recursion on Linux REQUIRED_MASK_BIT_SET!)
    if (qpos != UINT32_MAX && cpos != UINT32_MAX) {
        uint32_t ts = s, te = e, tq = qpos, tc = cpos;
        for (int t_iter = 0; t_iter < 48; t_iter++) {
            int64_t cv = 0;
            int fr = try_eval_fast_const(ts, tq, cv);
            if (fr == 0) return memo_store(false, 0, 0);
            if (fr < 0 && !is_range_pure_const(ts, tq, cv, pdep + 1)) return memo_store(false, 0, 0);
            if (cv != 0) {
                if (tq + 1 == tc) { out_val = cv; return memo_store(true, out_val, 0); }
                ts = tq + 1; te = tc;
            } else {
                ts = tc + 1;
            }
            peel_outer_parens(ts, te);
            tq = UINT32_MAX; tc = UINT32_MAX;
            int pd = 0, bd = 0, sd = 0, qd = 0;
            for (uint32_t p = ts; p < te; p++) {
                uint8_t k = __ldg(cur.kinds + p);
                if (k == TK_LPAREN || k == TK_LBRACE || k == TK_LBRACK) {
                    if (dm) { uint32_t m = __ldg(dm + p); if (m != UINT32_MAX && m < te) { p = m; continue; } }
                    if (k == TK_LPAREN) pd++; else if (k == TK_LBRACE) bd++; else sd++;
                } else if (k == TK_RPAREN) pd--;
                else if (k == TK_RBRACE) bd--;
                else if (k == TK_RBRACK) sd--;
                else if (pd == 0 && bd == 0 && sd == 0) {
                    if (k == TK_QUEST) { if (qd == 0 && tq == UINT32_MAX) tq = p; qd++; }
                    else if (k == TK_COLON && qd > 0) { qd--; if (qd == 0 && tc == UINT32_MAX) tc = p; }
                }
            }
            if (tq == UINT32_MAX || tc == UINT32_MAX) {
                int fr2 = try_eval_fast_const(ts, te, out_val);
                if (fr2 == 1) return memo_store(true, out_val, 0);
                if (fr2 == 0) return memo_store(false, 0, 0);
                bool ok = is_range_pure_const(ts, te, out_val, pdep + 1);
                return memo_store(ok, out_val, 0);
            }
        }
        return memo_store(false, 0, 0);
    }
    // 2. Top-level `||` short-circuit (ITERATIVE O(N) with O(1) d_match jumps!)
    if (first_lor != UINT32_MAX) {
        uint32_t seg_s = s;
        uint32_t p = first_lor;
        int pd = 0, bd = 0, sd = 0;
        while (true) {
            int64_t sv = 0;
            if (!is_range_pure_const(seg_s, p, sv, pdep + 1)) return memo_store(false, 0, 0);
            if (sv != 0) { out_val = 1; return memo_store(true, 1, 1); }
            if (p >= e) { out_val = 0; return memo_store(true, 0, 1); }
            seg_s = p + 1;
            p = seg_s;
            while (p < e) {
                uint8_t k = __ldg(cur.kinds + p);
                if (k == TK_LPAREN || k == TK_LBRACE || k == TK_LBRACK) {
                    if (dm) { uint32_t m = __ldg(dm + p); if (m != UINT32_MAX && m < e) { p = m + 1; continue; } }
                    if (k == TK_LPAREN) pd++; else if (k == TK_LBRACE) bd++; else sd++;
                } else if (k == TK_RPAREN) pd--;
                else if (k == TK_RBRACE) bd--;
                else if (k == TK_RBRACK) sd--;
                else if (pd == 0 && bd == 0 && sd == 0 && k == TK_LOR) break;
                p++;
            }
        }
    }
    // 3. Top-level `&&` short-circuit (ITERATIVE O(N) with O(1) d_match jumps!)
    if (first_land != UINT32_MAX) {
        uint32_t seg_s = s;
        uint32_t p = first_land;
        int pd = 0, bd = 0, sd = 0;
        while (true) {
            int64_t sv = 0;
            if (!is_range_pure_const(seg_s, p, sv, pdep + 1)) return memo_store(false, 0, 0);
            if (sv == 0) { out_val = 0; return memo_store(true, 0, 1); }
            if (p >= e) { out_val = 1; return memo_store(true, 1, 1); }
            seg_s = p + 1;
            p = seg_s;
            while (p < e) {
                uint8_t k = __ldg(cur.kinds + p);
                if (k == TK_LPAREN || k == TK_LBRACE || k == TK_LBRACK) {
                    if (dm) { uint32_t m = __ldg(dm + p); if (m != UINT32_MAX && m < e) { p = m + 1; continue; } }
                    if (k == TK_LPAREN) pd++; else if (k == TK_LBRACE) bd++; else sd++;
                } else if (k == TK_RPAREN) pd--;
                else if (k == TK_RBRACE) bd--;
                else if (k == TK_RBRACK) sd--;
                else if (pd == 0 && bd == 0 && sd == 0 && k == TK_LAND) break;
                p++;
            }
        }
    }
    // Fast zero-ABI-call iterative Shunting-Yard evaluator (handles >95% of pure integer clauses in ~120 cycles!)
    {
        int fr = try_eval_fast_const(s, e, out_val);
        if (fr == 1) return memo_store(true, out_val, 0);
        if (fr == 0) return memo_store(false, 0, 0);
    }
    // Quick purity scan across [s, e) (fallback for sizeof / casts / __builtin_* / const-return helpers)
    for (uint32_t p = s; p < e; p++) {
        uint8_t k = __ldg(cur.kinds + p);
        if (k == TK_STR || k == TK_FLOAT || k == TK_INC || k == TK_DEC ||
            (k >= TK_ASSIGN && k <= TK_OR_ASSIGN) || k == TK_COMMA ||
            k == TK_LBRACE || k == TK_RBRACE || k == TK_ARROW || k == TK_DOT ||
            k == TK_LBRACK || k == TK_RBRACK || k == TK_GENERIC || k == TK_ASM) {
            return memo_store(false, 0, 0);
        }
        if (k == TK_SIZEOF || k == TK_ALIGNOF || k == TK_BUILTIN_OFFSETOF ||
            k == TK_BUILTIN_TYPES_COMPAT || k == TK_BUILTIN_CONSTANT_P) {
            if (p + 1 < e && __ldg(cur.kinds + p + 1) == TK_LPAREN) {
                if (dm) {
                    uint32_t m = __ldg(dm + p + 1);
                    if (m != UINT32_MAX && m < e) { p = m; continue; }
                }
                int d = 1; p += 2;
                while (p < e && d > 0) {
                    if (cur.kinds[p] == TK_LPAREN) d++;
                    else if (cur.kinds[p] == TK_RPAREN) d--;
                    p++;
                }
                p--;
                continue;
            }
            return memo_store(false, 0, 0);
        }
        if (k == TK_BUILTIN_EXPECT && p + 1 < e && cur.kinds[p + 1] == TK_LPAREN) {
            // Allow `__builtin_expect(const_expr, 0/1)` by scanning its balanced args (allowing top-level comma inside)!
            int d = 1; uint32_t q = p + 2;
            uint32_t comma_at = UINT32_MAX;
            while (q < e && d > 0) {
                if (cur.kinds[q] == TK_LPAREN) d++;
                else if (cur.kinds[q] == TK_RPAREN) d--;
                else if (cur.kinds[q] == TK_COMMA && d == 1 && comma_at == UINT32_MAX) comma_at = q;
                q++;
            }
            if (d == 0 && comma_at != UINT32_MAX) {
                int64_t tmp1 = 0, tmp2 = 0;
                if (is_range_pure_const(p + 2, comma_at, tmp1) && is_range_pure_const(comma_at + 1, q - 1, tmp2)) {
                    p = q - 1;
                    continue;
                }
            }
            return false;
        }
        if (k == TK_IDENT) {
            uint64_t h = cur.vals[p];
            const char* nm = cur.src + cur.offs[p];
            uint32_t nl = cur.lens[p];
            int32_t li = find_local(h, nm, nl);
            if (li >= 0) {
                if (sc->locals[li].kind == 3 || sc->locals[li].kind == 2 ||
                    (sc->locals[li].kind == 0 && sc->locals[li].known_kind == 1)) continue; // local enumval/typedef/known const
                return false; // local variable!
            }
            int32_t sid = tu_find_sym(*env, cur.src, env->sym_hash, h, nm, nl);
            if (sid >= 0 && (env->syms[sid].kind == SYM_ENUMVAL || env->syms[sid].kind == SYM_TYPEDEF)) continue;
            if (sid >= 0 && env->syms[sid].kind == SYM_FUNC && env->syms[sid].is_inline_asm == 2 &&
                p + 1 < e && cur.kinds[p + 1] == TK_LPAREN) {
                // Constant-return `static inline` helper (e.g. `pgtable_l5_enabled()`, `folio_test_hugetlb(f)`)!
                // Verify args have no side effects (`=`, `++`, `--`, calls)!
                int d = 1; uint32_t q = p + 2; bool safe = true;
                while (q < e && d > 0) {
                    uint8_t ak = cur.kinds[q];
                    if (ak == TK_INC || ak == TK_DEC || ak == TK_ASM || ak == TK_LBRACE ||
                        (ak >= TK_ASSIGN && ak <= TK_OR_ASSIGN)) { safe = false; break; }
                    if (ak == TK_IDENT && q + 1 < e && cur.kinds[q + 1] == TK_LPAREN) {
                        int32_t asid = tu_find_sym(*env, cur.src, env->sym_hash, cur.vals[q], cur.src + cur.offs[q], cur.lens[q]);
                        if (asid < 0 || env->syms[asid].is_inline_asm != 2) { safe = false; break; }
                    }
                    if (ak == TK_LPAREN) d++; else if (ak == TK_RPAREN) d--;
                    q++;
                }
                if (safe && d == 0) { p = q - 1; continue; }
            }
            return false; // global variable, function, or unknown!
        }
        if (k == TK_LPAREN && p + 1 < e) {
            // Allow casts `(type)` and parenthesized expressions; disallow function calls `)(`
            if (p > s && (cur.kinds[p - 1] == TK_RPAREN)) return false;
        }
        // Disallow unary deref `*x` or address-of `&x` (heuristic: `*` after unary/open, `&` after unary/open)
        if ((k == TK_STAR || k == TK_AMP) && (p == s || cur.kinds[p - 1] == TK_LPAREN ||
            cur.kinds[p - 1] == TK_QUEST || cur.kinds[p - 1] == TK_COLON)) {
            // Could be pointer cast `(int*)` -> check if followed by `)` or `*`
            if (k == TK_STAR && p + 1 < e && (cur.kinds[p + 1] == TK_RPAREN || cur.kinds[p + 1] == TK_STAR ||
                cur.kinds[p + 1] == TK_CONST || cur.kinds[p + 1] == TK_VOLATILE || cur.kinds[p + 1] == TK_RESTRICT)) {
                continue;
            }
            return false;
        }
    }
    // Evaluate using ConstEval on [s, e) with local variable visibility for sizeof(*(ptr))!
    TokCursor ec{cur.ts, s, e, cur.dscr};
    LocalTypedefTable lt = get_ltabs();
    ConstEval ev{ec, *env, 0, &lt};
    out_val = ev.eval_cond();
    bool ok = (ec.pos == e && !ev.failed);
    return memo_store(ok, out_val, 0);
}


// Helper: check if token range [a, b) may have runtime side effects
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::range_may_have_se(uint32_t a, uint32_t b) {
    for (uint32_t p = a; p < b; p++) {
        uint8_t k = cur.kinds[p];
        if (k == TK_INC || k == TK_DEC || k == TK_ASM || k == TK_LBRACE ||
            (k >= TK_ASSIGN && k <= TK_OR_ASSIGN)) return true;
        if (k == TK_IDENT && p + 1 < b && cur.kinds[p + 1] == TK_LPAREN) {
            int32_t sid = tu_find_sym(*env, cur.src, env->sym_hash, cur.vals[p], cur.src + cur.offs[p], cur.lens[p]);
            if (sid < 0 || (env->syms[sid].is_inline_asm != 2 && env->syms[sid].is_inline_asm != 3)) return true;
        }
    }
    return false;
}


// Short-circuit constant-boolean evaluator for `if (cond)` dead-branch elimination:
// Handles `0 && runtime()`, `runtime() && 0`, `1 || runtime()`, `runtime() || 1`,
// `likely(0 && ...)`, `flags & 0`, `!1`, and constant-return `static inline`!
// If `out_has_se` is non-null, sets `*out_has_se = true` when a runtime operand must still
// be evaluated for side effects before taking the known constant branch!
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::is_range_const_bool(uint32_t s, uint32_t e, int64_t& out_val, int bdep, bool* out_has_se) {
    ConstProfGuard _pg(prof);
    if (bdep > 48 || s >= e || e - s > 16384) return false;
    uint32_t orig_s = s, orig_e = e;
    if (orig_e - orig_s >= 6u) {
        const ConstMemoEntry& me = sc->const_memo[memo_idx(orig_s, orig_e)];
        if (me.epoch == const_memo_epoch && me.s == orig_s && me.e == orig_e) {
            if (me.status == 1u || me.status == 3u) { out_val = me.val; return true; }
            if (me.status == 4u) {
                if (out_has_se) { *out_has_se = true; out_val = me.val; return true; }
                return false;
            }
            if (me.status == 5u) return false;
            if (me.status == 6u && !out_has_se) return false;
        }
    }
    // O(1) fast path / fast reject for 1-token expressions
    if (e - s == 1) {
        uint8_t k0 = __ldg(cur.kinds + s);
        if (k0 == TK_INT || k0 == TK_CHAR) { out_val = (int64_t)__ldg(cur.vals + s); return true; }
        if (k0 == TK_IDENT) {
            int32_t li = find_local(__ldg(cur.vals + s), cur.src + __ldg(cur.offs + s), __ldg(cur.lens + s));
            if (li >= 0) {
                if (sc->locals[li].kind == 0 && sc->locals[li].known_kind == 1) { out_val = sc->locals[li].enum_val; return true; }
                if (sc->locals[li].kind == 3) { out_val = sc->locals[li].enum_val; return true; }
                return false;
            }
            int32_t sid = tu_find_sym(*env, cur.src, env->sym_hash, __ldg(cur.vals + s), cur.src + __ldg(cur.offs + s), __ldg(cur.lens + s));
            if (sid >= 0 && env->syms[sid].kind == SYM_ENUMVAL) { out_val = env->syms[sid].val; return true; }
            return false;
        }
        return false;
    }
    // O(1) peel wrapping parentheses `( ... )` using d_match!
    peel_outer_parens(s, e);
    if (e - s == 1) {
        uint8_t k0 = __ldg(cur.kinds + s);
        if (k0 == TK_INT || k0 == TK_CHAR) { out_val = (int64_t)__ldg(cur.vals + s); return true; }
        if (k0 == TK_IDENT) {
            int32_t li = find_local(__ldg(cur.vals + s), cur.src + __ldg(cur.offs + s), __ldg(cur.lens + s));
            if (li >= 0) {
                if (sc->locals[li].kind == 0 && sc->locals[li].known_kind == 1) { out_val = sc->locals[li].enum_val; return true; }
                if (sc->locals[li].kind == 3) { out_val = sc->locals[li].enum_val; return true; }
                return false;
            }
            int32_t sid = tu_find_sym(*env, cur.src, env->sym_hash, __ldg(cur.vals + s), cur.src + __ldg(cur.offs + s), __ldg(cur.lens + s));
            if (sid >= 0 && env->syms[sid].kind == SYM_ENUMVAL) { out_val = env->syms[sid].val; return true; }
            return false;
        }
        return false;
    }
    auto memo_bstore = [&](bool ok, int64_t v, bool has_se_flag, bool pure_bool) -> bool {
        if (orig_e - orig_s >= 6u) {
            uint32_t mi = memo_idx(orig_s, orig_e);
            const ConstMemoEntry& cur_m = sc->const_memo[mi];
            // Never downgrade an existing pure_true entry for the same range!
            if (!(cur_m.epoch == const_memo_epoch && cur_m.s == orig_s && cur_m.e == orig_e && cur_m.status == 1u)) {
                uint8_t st = ok ? (has_se_flag ? 4u : (pure_bool ? 1u : 3u)) : (out_has_se ? 5u : 6u);
                if (st != 0u) sc->const_memo[mi] = {orig_s, orig_e, const_memo_epoch, st, pure_bool ? (uint8_t)1u : (uint8_t)0u, 0u, v};
            }
        }
        if ((s != orig_s || e != orig_e) && e - s >= 6u) {
            uint32_t mi = memo_idx(s, e);
            const ConstMemoEntry& cur_m = sc->const_memo[mi];
            if (!(cur_m.epoch == const_memo_epoch && cur_m.s == s && cur_m.e == e && cur_m.status == 1u)) {
                uint8_t st = ok ? (has_se_flag ? 4u : (pure_bool ? 1u : 3u)) : (out_has_se ? 5u : 6u);
                if (st != 0u) sc->const_memo[mi] = {s, e, const_memo_epoch, st, pure_bool ? (uint8_t)1u : (uint8_t)0u, 0u, v};
            }
        }
        return ok;
    };
    const uint32_t* dm = cur.ts->d_match;
    // O(1) Fast-path for `__builtin_constant_p(arg)` (avoids full ConstEval on Linux `cpu_feature_enabled` / `static_cpu_has`!)
    if (dm && s + 3 < e && __ldg(cur.kinds + s) == TK_BUILTIN_CONSTANT_P &&
        __ldg(cur.kinds + s + 1) == TK_LPAREN && __ldg(dm + s + 1) == e - 1) {
        int64_t dummy = 0;
        out_val = is_range_pure_const(s + 2, e - 1, dummy, bdep + 1) ? 1 : 0;
        return memo_bstore(true, out_val, false, true);
    }
    // Unwrap `__builtin_expect(inner, expected)` using O(1) d_match jumps!
    if (s + 3 < e && __ldg(cur.kinds + s) == TK_BUILTIN_EXPECT && __ldg(cur.kinds + s + 1) == TK_LPAREN && __ldg(cur.kinds + e - 1) == TK_RPAREN) {
        if (!dm || __ldg(dm + s + 1) == e - 1) {
            uint32_t comma_at = UINT32_MAX;
            int d = 0;
            for (uint32_t p = s + 2; p < e - 1; p++) {
                uint8_t k = __ldg(cur.kinds + p);
                if (k == TK_LPAREN || k == TK_LBRACE || k == TK_LBRACK) {
                    if (dm) { uint32_t m = __ldg(dm + p); if (m != UINT32_MAX && m < e - 1) { p = m; continue; } }
                    d++;
                } else if (k == TK_RPAREN || k == TK_RBRACE || k == TK_RBRACK) d--;
                else if (k == TK_COMMA && d == 0) { comma_at = p; break; }
            }
            if (comma_at != UINT32_MAX) {
                bool se = false;
                bool ok = is_range_const_bool(s + 2, comma_at, out_val, bdep + 1, out_has_se ? &se : nullptr);
                if (ok && out_has_se && se) *out_has_se = true;
                return memo_bstore(ok, out_val, se, false);
            }
        }
    }
    // SINGLE O(top-level tokens) scan using O(1) d_match jumps over `(...)`, `{...}`, `[...]`!
    uint32_t qpos = UINT32_MAX, cpos = UINT32_MAX;
    uint32_t first_lor = UINT32_MAX, first_land = UINT32_MAX, first_amp = UINT32_MAX;
    bool has_or_xor = false, has_bin_after_s = false, has_impure = false, has_meta_kw = false;
    {
        int pd = 0, bd = 0, sd = 0, qd = 0;
        for (uint32_t p = s; p < e; p++) {
            uint8_t k = __ldg(cur.kinds + p);
            if (k == TK_LPAREN || k == TK_LBRACE || k == TK_LBRACK) {
                if (k != TK_LPAREN && pd == 0) has_impure = true;
                if (dm) {
                    uint32_t m = __ldg(dm + p);
                    if (m != UINT32_MAX && m < e) { p = m; continue; }
                }
                if (k == TK_LPAREN) pd++; else if (k == TK_LBRACE) bd++; else sd++;
                continue;
            }
            if (k == TK_RPAREN) { pd--; continue; }
            if (k == TK_RBRACE) { bd--; continue; }
            if (k == TK_RBRACK) { sd--; continue; }
            if (k == TK_SIZEOF || k == TK_ALIGNOF || k == TK_BUILTIN_OFFSETOF ||
                k == TK_BUILTIN_TYPES_COMPAT || k == TK_BUILTIN_CONSTANT_P || k == TK_BUILTIN_EXPECT) {
                has_meta_kw = true;
            } else if (k == TK_INC || k == TK_DEC || (k >= TK_ASSIGN && k <= TK_OR_ASSIGN) || k == TK_ASM) {
                has_impure = true;
            } else if (pd == 0 && (k == TK_ARROW || k == TK_DOT || k == TK_STR || k == TK_GENERIC)) {
                has_impure = true;
            }
            if (pd == 0 && bd == 0 && sd == 0) {
                if (k == TK_COMMA) return memo_bstore(false, 0, false, false);
                if (k == TK_QUEST) { if (qd == 0 && qpos == UINT32_MAX) qpos = p; qd++; }
                else if (k == TK_COLON && qd > 0) { qd--; if (qd == 0 && cpos == UINT32_MAX) cpos = p; }
                else if (k == TK_LOR && first_lor == UINT32_MAX) first_lor = p;
                else if (k == TK_LAND && first_land == UINT32_MAX) first_land = p;
                else if (k == TK_PIPE || k == TK_CARET) { has_or_xor = true; if (p > s) has_bin_after_s = true; }
                else if (k == TK_AMP && p > s) {
                    uint8_t pk = __ldg(cur.kinds + p - 1);
                    if (pk == TK_IDENT || pk == TK_INT || pk == TK_CHAR || pk == TK_RPAREN ||
                        pk == TK_RBRACK || pk == TK_RBRACE || pk == TK_INC || pk == TK_DEC) {
                        if (first_amp == UINT32_MAX) first_amp = p;
                        has_bin_after_s = true;
                    }
                } else if (p > s && (k == TK_EQ || k == TK_NE || k == TK_LT || k == TK_LE || k == TK_GT || k == TK_GE ||
                                     k == TK_SHL || k == TK_SHR || k == TK_PLUS || k == TK_MINUS ||
                                     k == TK_STAR || k == TK_SLASH || k == TK_PERCENT ||
                                     (k >= TK_ASSIGN && k <= TK_OR_ASSIGN))) {
                    has_bin_after_s = true;
                }
            }
        }
    }
    // 1. Ternary `C ? T : F` (lowest precedence after comma)
    if (qpos != UINT32_MAX && cpos != UINT32_MAX) {
        int64_t cv = 0; bool cse = false;
        if (is_range_const_bool(s, qpos, cv, bdep + 1, out_has_se ? &cse : nullptr)) {
            if (cv != 0) {
                if (qpos + 1 == cpos) { if (out_has_se && cse) *out_has_se = true; out_val = 1; return memo_bstore(true, 1, cse, false); }
                bool tse = false;
                if (is_range_const_bool(qpos + 1, cpos, out_val, bdep + 1, out_has_se ? &tse : nullptr)) {
                    if (out_has_se && (cse || tse)) *out_has_se = true;
                    return memo_bstore(true, out_val, cse || tse, false);
                }
            } else {
                bool fse = false;
                if (is_range_const_bool(cpos + 1, e, out_val, bdep + 1, out_has_se ? &fse : nullptr)) {
                    if (out_has_se && (cse || fse)) *out_has_se = true;
                    return memo_bstore(true, out_val, cse || fse, false);
                }
            }
        }
        return memo_bstore(false, 0, false, false);
    }
    // 2. Logical OR `||` (ITERATIVE O(N) with O(1) d_match jumps!)
    if (first_lor != UINT32_MAX) {
        uint32_t seg_s = s, p = first_lor;
        bool all_const = true, any_se = false;
        bool is_kern = is_kernel_model();
        int pd = 0, bd = 0, sd = 0;
        while (true) {
            int64_t sv = 0; bool sse = false;
            bool try_seg = all_const || is_kern || (p - seg_s <= 4u);
            if (try_seg && is_range_const_bool(seg_s, p, sv, bdep + 1, out_has_se ? &sse : nullptr)) {
                if (sse) any_se = true;
                if (sv != 0) {
                    if (all_const || out_has_se || !any_se) {
                        if (out_has_se && any_se) *out_has_se = true;
                        out_val = 1;
                        return memo_bstore(true, 1, any_se, all_const && !any_se);
                    }
                    return memo_bstore(false, 0, false, false);
                }
            } else {
                all_const = false;
                if (!any_se && range_may_have_se(seg_s, p)) any_se = true;
                if (any_se && !out_has_se) return memo_bstore(false, 0, false, false);
            }
            if (p >= e) {
                if (all_const) {
                    if (out_has_se && any_se) *out_has_se = true;
                    out_val = 0;
                    return memo_bstore(true, 0, any_se, !any_se);
                }
                return memo_bstore(false, 0, false, false);
            }
            seg_s = p + 1; p = seg_s;
            while (p < e) {
                uint8_t k = __ldg(cur.kinds + p);
                if (k == TK_LPAREN || k == TK_LBRACE || k == TK_LBRACK) {
                    if (dm) { uint32_t m = __ldg(dm + p); if (m != UINT32_MAX && m < e) { p = m + 1; continue; } }
                    if (k == TK_LPAREN) pd++; else if (k == TK_LBRACE) bd++; else sd++;
                } else if (k == TK_RPAREN) pd--;
                else if (k == TK_RBRACE) bd--;
                else if (k == TK_RBRACK) sd--;
                else if (pd == 0 && bd == 0 && sd == 0 && k == TK_LOR) break;
                p++;
            }
        }
    }
    // 3. Logical AND `&&` (ITERATIVE O(N) with O(1) d_match jumps!)
    if (first_land != UINT32_MAX) {
        uint32_t seg_s = s, p = first_land;
        bool all_const = true, any_se = false;
        bool is_kern = is_kernel_model();
        int pd = 0, bd = 0, sd = 0;
        while (true) {
            int64_t sv = 0; bool sse = false;
            bool try_seg = all_const || is_kern || (p - seg_s <= 4u);
            if (try_seg && is_range_const_bool(seg_s, p, sv, bdep + 1, out_has_se ? &sse : nullptr)) {
                if (sse) any_se = true;
                if (sv == 0) {
                    if (all_const || out_has_se || !any_se) {
                        if (out_has_se && any_se) *out_has_se = true;
                        out_val = 0;
                        return memo_bstore(true, 0, any_se, all_const && !any_se);
                    }
                    return memo_bstore(false, 0, false, false);
                }
            } else {
                all_const = false;
                if (!any_se && range_may_have_se(seg_s, p)) any_se = true;
                if (any_se && !out_has_se) return memo_bstore(false, 0, false, false);
            }
            if (p >= e) {
                if (all_const) {
                    if (out_has_se && any_se) *out_has_se = true;
                    out_val = 1;
                    return memo_bstore(true, 1, any_se, !any_se);
                }
                return memo_bstore(false, 0, false, false);
            }
            seg_s = p + 1; p = seg_s;
            while (p < e) {
                uint8_t k = __ldg(cur.kinds + p);
                if (k == TK_LPAREN || k == TK_LBRACE || k == TK_LBRACK) {
                    if (dm) { uint32_t m = __ldg(dm + p); if (m != UINT32_MAX && m < e) { p = m + 1; continue; } }
                    if (k == TK_LPAREN) pd++; else if (k == TK_LBRACE) bd++; else sd++;
                } else if (k == TK_RPAREN) pd--;
                else if (k == TK_RBRACE) bd--;
                else if (k == TK_RBRACK) sd--;
                else if (pd == 0 && bd == 0 && sd == 0 && k == TK_LAND) break;
                p++;
            }
        }
    }
    // 4. Bitwise `& 0` (only when no lower-precedence `|` or `^`)
    if (first_amp != UINT32_MAX && !has_or_xor) {
        int pd = 0, bd = 0, sd = 0;
        for (uint32_t p = first_amp; p < e; p++) {
            uint8_t k = __ldg(cur.kinds + p);
            if (k == TK_LPAREN || k == TK_LBRACE || k == TK_LBRACK) {
                if (dm) { uint32_t m = __ldg(dm + p); if (m != UINT32_MAX && m < e) { p = m; continue; } }
                if (k == TK_LPAREN) pd++; else if (k == TK_LBRACE) bd++; else sd++;
            } else if (k == TK_RPAREN) pd--;
            else if (k == TK_RBRACE) bd--;
            else if (k == TK_RBRACK) sd--;
            else if (pd == 0 && bd == 0 && sd == 0 && k == TK_AMP && p > s) {
                uint8_t pk = __ldg(cur.kinds + p - 1);
                if (pk != TK_IDENT && pk != TK_INT && pk != TK_CHAR && pk != TK_RPAREN &&
                    pk != TK_RBRACK && pk != TK_RBRACE && pk != TK_INC && pk != TK_DEC) continue;
                int64_t v = 0;
                if (is_range_pure_const(p + 1, e, v) && v == 0) {
                    bool lhs_se = range_may_have_se(s, p);
                    if (!lhs_se || out_has_se) { if (out_has_se && lhs_se) *out_has_se = true; out_val = 0; return memo_bstore(true, 0, lhs_se, false); }
                }
                if (is_range_pure_const(s, p, v) && v == 0) {
                    bool rhs_se = range_may_have_se(p + 1, e);
                    if (!rhs_se || out_has_se) { if (out_has_se && rhs_se) *out_has_se = true; out_val = 0; return memo_bstore(true, 0, rhs_se, false); }
                }
            }
        }
    }
    // 5. Unary `!expr` (only when NO top-level binary operator splits the expression)
    if (s + 1 < e && __ldg(cur.kinds + s) == TK_BANG && !has_bin_after_s) {
        int64_t iv = 0; bool ise = false;
        if (is_range_const_bool(s + 1, e, iv, bdep + 1, out_has_se ? &ise : nullptr)) {
            if (out_has_se && ise) *out_has_se = true;
            out_val = (iv == 0) ? 1 : 0;
            return memo_bstore(true, out_val, ise, false);
        }
    }
    // Fast reject: if an impure token (`->`, `.`, `[`, `{`, `=`, `++`, etc.) was seen at top level and no `sizeof`/`__builtin_*` wraps it!
    if (has_impure && !has_meta_kw) return memo_bstore(false, 0, false, false);
    if (!has_impure && !has_meta_kw) {
        int fr = try_eval_fast_const(s, e, out_val);
        if (fr == 1) return memo_bstore(true, out_val, false, true);
        if (fr == 0) return memo_bstore(false, 0, false, false);
    }
    bool ok = is_range_pure_const(s, e, out_val);
    if (!ok) return memo_bstore(false, 0, false, false);
    return true;
}


// Check if a dead-branch token range contains a C statement label (`ident:`) that a `goto` might target
// (e.g. Linux 6.12 `scoped_guard`: `if (0) { __UNIQUE_ID_label: break; } else { ... }`)!
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::range_has_label(uint32_t s, uint32_t e) const {
    int pd = 0;
    for (uint32_t p = s; p + 1 < e; p++) {
        uint8_t k = cur.kinds[p];
        if (k == TK_LPAREN) pd++;
        else if (k == TK_RPAREN) { if (pd > 0) pd--; }
        else if (pd == 0 && k == TK_IDENT && cur.kinds[p + 1] == TK_COLON) {
            if (p == s) return true;
            uint8_t prev = cur.kinds[p - 1];
            if (prev == TK_LBRACE || prev == TK_SEMI || prev == TK_RBRACE ||
                prev == TK_COLON || prev == TK_RPAREN || prev == TK_ELSE) {
                return true;
            }
        }
    }
    return false;
}


// Skip one balanced C statement (for dead-branch elimination on constant `if (0)` / `if (1)`)!
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::skip_dead_stmt(int depth) {
    if (depth > 128 || cur.pos >= cur.end) return;
    uint8_t k = cur.kind();
    if (k == TK_SEMI) { cur.pos++; return; }
    if (k == TK_LBRACE) { cur.skip_balanced(TK_LBRACE, TK_RBRACE); return; }
    if (k == TK_IF) {
        cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        skip_dead_stmt(depth + 1);
        if (cur.match(TK_ELSE)) skip_dead_stmt(depth + 1);
        return;
    }
    if (k == TK_WHILE || k == TK_FOR || k == TK_SWITCH) {
        cur.pos++; cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        skip_dead_stmt(depth + 1);
        return;
    }
    if (k == TK_DO) {
        cur.pos++; skip_dead_stmt(depth + 1);
        if (cur.match(TK_WHILE)) cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        cur.match(TK_SEMI);
        return;
    }
    if ((k == TK_IDENT && cur.kind(1) == TK_COLON) || k == TK_DEFAULT) {
        cur.pos += (k == TK_DEFAULT) ? 1 : 2;
        if (k == TK_DEFAULT) cur.match(TK_COLON);
        skip_dead_stmt(depth + 1);
        return;
    }
    if (k == TK_CASE) {
        cur.pos++;
        while (cur.pos < cur.end && cur.kind() != TK_COLON) {
            if (cur.kind() == TK_LPAREN) cur.skip_balanced(TK_LPAREN, TK_RPAREN);
            else cur.pos++;
        }
        cur.match(TK_COLON);
        skip_dead_stmt(depth + 1);
        return;
    }
    // Simple statement: scan to matching ';' at paren/brace/bracket depth 0
    while (cur.pos < cur.end) {
        uint8_t tk = cur.kind();
        if (tk == TK_LPAREN) cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        else if (tk == TK_LBRACE) cur.skip_balanced(TK_LBRACE, TK_RBRACE);
        else if (tk == TK_LBRACK) cur.skip_balanced(TK_LBRACK, TK_RBRACK);
        else if (tk == TK_SEMI) { cur.pos++; break; }
        else if (tk == TK_RBRACE) break;
        else cur.pos++;
    }
}


// Skip one balanced expression up to stop token (`,` or `)` or `:`) at depth 0
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::skip_dead_expr(uint8_t stop1, uint8_t stop2) {
    while (cur.pos < cur.end) {
        uint8_t tk = cur.kind();
        if (tk == stop1 || tk == stop2) break;
        if (tk == TK_RPAREN || tk == TK_RBRACE || tk == TK_RBRACK || tk == TK_SEMI) break;
        if (tk == TK_LPAREN) cur.skip_balanced(TK_LPAREN, TK_RPAREN);
        else if (tk == TK_LBRACE) cur.skip_balanced(TK_LBRACE, TK_RBRACE);
        else if (tk == TK_LBRACK) cur.skip_balanced(TK_LBRACK, TK_RBRACK);
        else if (tk == TK_QUEST && stop1 == TK_COLON) {
            // Skip nested ternary `? ... :`
            cur.pos++;
            skip_dead_expr(TK_COLON, TK_EOF);
            cur.match(TK_COLON);
        } else cur.pos++;
    }
}

