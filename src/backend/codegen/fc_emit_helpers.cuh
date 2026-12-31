#pragma once
// Included by backend/codegen/func_compiler.cuh (out-of-class template members)


// Find or synthesize an extern function symbol by C-string name (for __builtin_memcpy etc.)
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ int32_t FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::find_or_add_extern_func(const char* cname, uint32_t clen, uint32_t ret_t) {
    uint64_t h = fnv1a_hash(cname, clen);
    int32_t sid = tu_find_sym(*env, cur.src, env->sym_hash, h, cname, clen);
    if (sid >= 0) return sid;
    uint32_t soff = atomicAdd(&env->synth_used, clen + 1);
    if (soff + clen < env->synth_cap) {
        for (uint32_t i = 0; i < clen; i++) env->synth_names[soff + i] = cname[i];
        env->synth_names[soff + clen] = '\0';
    }
    TypeRec ft{};
    ft.kind = TY_FUNC; ft.is_complete = 1; ft.size = 8; ft.align = 8; ft.base = ret_t;
    uint32_t ftid = tu_alloc_type(*env, ft);
    SymRec sr{};
    sr.name_hash = h; sr.name_off = soff | 0x80000000u; sr.name_len = clen;
    sr.type_id = ftid; sr.kind = SYM_FUNC; sr.linkage = LINK_EXTERN; sr.section = SEC_UNDEF;
    return tu_add_sym(*env, env->sym_hash, sr);
}


// ---- Load / Store helpers ----
// Load scalar of type `tid` from address in `base_reg + disp` into RAX (int/ptr) or XMM0 (float/double)
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_load_slow(uint32_t tid, uint8_t base_reg, int32_t disp, uint8_t seg) {
    const TypeRec& t = env->types[tid];
    switch (t.kind) {
        case TY_BOOL:
        case TY_U8:   if (seg) a.set_next_seg(seg); a.movzx_rm8(RAX, base_reg, disp); break;
        case TY_I8:   if (seg) a.set_next_seg(seg); a.movsx_rm8(RAX, base_reg, disp); break;
        case TY_U16:  if (seg) a.set_next_seg(seg); a.movzx_rm16(RAX, base_reg, disp); break;
        case TY_I16:  if (seg) a.set_next_seg(seg); a.movsx_rm16(RAX, base_reg, disp); break;
        case TY_ENUM:
            if (seg) a.set_next_seg(seg);
            if (t.size == 1) { if (t.is_unsigned) a.movzx_rm8(RAX, base_reg, disp); else a.movsx_rm8(RAX, base_reg, disp); }
            else if (t.size == 2) { if (t.is_unsigned) a.movzx_rm16(RAX, base_reg, disp); else a.movsx_rm16(RAX, base_reg, disp); }
            else if (t.size == 8) { a.mov_rm64(RAX, base_reg, disp); }
            else { if (t.is_unsigned) a.mov_rm32(RAX, base_reg, disp); else a.movsxd_rm(RAX, base_reg, disp); }
            break;
        case TY_F32:  a.movss_xm(XMM0, base_reg, disp); break;
        case TY_F64:
        case TY_F80:  a.movsd_xm(XMM0, base_reg, disp); break;
        default:
            // Aggregate / array: leave address in RAX!
            if (base_reg != RAX || disp != 0) a.lea(RAX, base_reg, disp, t.size ? t.size : 8);
            break;
    }
}

template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __forceinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_load(uint32_t tid, uint8_t base_reg, int32_t disp, uint8_t seg) {
    uint8_t tk = env->types[tid].kind;
    if (tk == TY_I64 || tk == TY_U64 || tk == TY_PTR) { if (seg) a.set_next_seg(seg); a.mov_rm64(RAX, base_reg, disp); return; }
    if (tk == TY_I32) { if (seg) a.set_next_seg(seg); a.movsxd_rm(RAX, base_reg, disp); return; }
    if (tk == TY_U32) { if (seg) a.set_next_seg(seg); a.mov_rm32(RAX, base_reg, disp); return; }
    emit_load_slow(tid, base_reg, disp, seg);
}


// Store RAX (or XMM0) of type `tid` into [base_reg + disp]
// For aggregates: RAX holds src address -> memcpy `t.size` bytes to [base_reg + disp]!
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_store_slow(uint32_t tid, uint8_t base_reg, int32_t disp, uint8_t seg) {
    const TypeRec& t = env->types[tid];
    switch (t.kind) {
        case TY_BOOL:
            a.test_rr64(RAX, RAX); a.setcc(CC_NE, RAX);
            if (seg) a.set_next_seg(seg);
            a.mov_mr8(base_reg, disp, RAX); break;
        case TY_I8: case TY_U8:   if (seg) a.set_next_seg(seg); a.mov_mr8(base_reg, disp, RAX); break;
        case TY_I16: case TY_U16: if (seg) a.set_next_seg(seg); a.mov_mr16(base_reg, disp, RAX); break;
        case TY_ENUM:
            if (seg) a.set_next_seg(seg);
            if (t.size == 1) a.mov_mr8(base_reg, disp, RAX);
            else if (t.size == 2) a.mov_mr16(base_reg, disp, RAX);
            else if (t.size == 8) a.mov_mr64(base_reg, disp, RAX);
            else a.mov_mr32(base_reg, disp, RAX);
            break;
        case TY_F32: a.movss_mx(base_reg, disp, XMM0); break;
        case TY_F64: case TY_F80: a.movsd_mx(base_reg, disp, XMM0); break;
        case TY_STRUCT: case TY_UNION: case TY_I128: case TY_U128:
            if (t.size > 0) {
                a.push(RDI); a.push(RSI); a.push(RCX);
                a.mov_rr64(RSI, RAX);
                a.lea(RDI, base_reg, disp, t.size ? t.size : 8);
                a.mov_ri64(RCX, t.size);
                a.rep_movsb();
                a.pop(RCX); a.pop(RSI); a.pop(RDI);
            }
            break;
        default: break;
    }
}

template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __forceinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_store(uint32_t tid, uint8_t base_reg, int32_t disp, uint8_t seg) {
    uint8_t tk = env->types[tid].kind;
    if (tk == TY_I64 || tk == TY_U64 || tk == TY_PTR) { if (seg) a.set_next_seg(seg); a.mov_mr64(base_reg, disp, RAX); return; }
    if (tk == TY_I32 || tk == TY_U32) { if (seg) a.set_next_seg(seg); a.mov_mr32(base_reg, disp, RAX); return; }
    emit_store_slow(tid, base_reg, disp, seg);
}


// Extract bitfield after loading storage unit into RAX
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_bitfield_extract(uint32_t tid, uint8_t bit_off, uint8_t bit_width) {
    if (bit_width == 0 || bit_width >= 64) return;
    const TypeRec& t = env->types[tid];
    if (t.is_unsigned || t.kind == TY_BOOL) {
        if (bit_off > 0) a.shr_i64(RAX, bit_off);
        uint64_t mask = (1ULL << bit_width) - 1ULL;
        a.mov_ri64(RCX, mask);
        a.and_rr64(RAX, RCX);
    } else {
        uint8_t shl_amt = (uint8_t)(64 - (bit_off + bit_width));
        uint8_t shr_amt = (uint8_t)(64 - bit_width);
        if (shl_amt > 0) a.shl_i64(RAX, shl_amt);
        if (shr_amt > 0) a.sar_i64(RAX, shr_amt);
    }
}


// Store RAX into bitfield at [dst_reg] (uses R11 for dst addr; clobbers RCX, RDX, R10, R11)
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_bitfield_store(uint32_t tid, uint8_t dst_reg, uint8_t bit_off, uint8_t bit_width, uint8_t seg) {
    a.mov_rr64(R11, dst_reg);     // preserve dst address in R11!
    uint64_t mask = (bit_width >= 64) ? ~0ULL : ((1ULL << bit_width) - 1ULL);
    a.mov_ri64(RCX, mask);
    a.and_rr64(RAX, RCX);         // val & mask
    a.mov_rr64(R10, RAX);         // save masked value
    if (bit_off > 0) a.shl_i64(R10, bit_off);
    // Load existing storage unit into RDX
    a.push(RAX);
    emit_load(tid, R11, 0, seg);
    a.mov_rr64(RDX, RAX);
    a.pop(RAX);
    uint64_t clear_mask = ~(mask << bit_off);
    a.mov_ri64(RCX, clear_mask);
    a.and_rr64(RDX, RCX);
    a.or_rr64(RDX, R10);
    a.push(RAX);
    a.mov_rr64(RAX, RDX);
    uint32_t raw_tid = (env->types[tid].kind == TY_BOOL) ? TID_U8 : tid;
    emit_store(raw_tid, R11, 0, seg);
    a.pop(RAX);
    // Sign-extend return value if signed bitfield
    if (!env->types[tid].is_unsigned && env->types[tid].kind != TY_BOOL && bit_width < 64) {
        uint8_t sh = (uint8_t)(64 - bit_width);
        a.shl_i64(RAX, sh);
        a.sar_i64(RAX, sh);
    }
}


// Type conversion: convert value currently in RAX / XMM0 from `from_tid` to `to_tid`
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __forceinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_cast(uint32_t from_tid, uint32_t to_tid) {
    if (from_tid == to_tid) return;
    uint8_t tk = env->types[to_tid].kind;
    if (tk == TY_VOID) return;
    if (tk == TY_I64 || tk == TY_U64 || tk == TY_PTR) {
        uint8_t fk = env->types[from_tid].kind;
        if ((fk >= TY_BOOL && fk <= TY_U64) || fk == TY_PTR || fk == TY_ENUM) return;
    }
    emit_cast_slow(from_tid, to_tid);
}

template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_cast_slow(uint32_t from_tid, uint32_t to_tid) {
    if (from_tid == to_tid) return;
    const TypeRec& f = env->types[from_tid];
    const TypeRec& t = env->types[to_tid];
    if (t.kind == TY_VOID) return;
    bool f128 = (f.kind == TY_I128 || f.kind == TY_U128);
    bool t128 = (t.kind == TY_I128 || t.kind == TY_U128);
    if (f128 && t128) return;
    if (t128 && !f128) {
        emit_cast(from_tid, (t.kind == TY_U128) ? TID_U64 : TID_I64);
        int32_t s = alloc_stack(16, 16);
        a.mov_mr64(RBP, s, RAX);
        if (t.kind == TY_U128) { a.xor_rr32(RCX, RCX); a.mov_mr64(RBP, s + 8, RCX); }
        else { a.cqo(); a.mov_mr64(RBP, s + 8, RDX); }
        a.lea(RAX, RBP, s, 16);
        return;
    }
    if (f128 && !t128) {
        if (t.kind == TY_BOOL) {
            a.mov_rm64(RCX, RAX, 8);
            a.mov_rm64(RAX, RAX, 0);
            a.or_rr64(RAX, RCX);
            a.test_rr64(RAX, RAX);
            a.setcc(CC_NE, RAX);
            return;
        }
        a.mov_rm64(RAX, RAX, 0);
        emit_cast(TID_U64, to_tid);
        return;
    }
    if (ty_is_agg(t) || t.kind == TY_ARRAY) return;

    bool ff = ty_is_float(f);
    bool tf = ty_is_float(t);

    if (t.kind == TY_BOOL) {
        if (ff) {
            a.pxor_xx(XMM1, XMM1);
            if (f.kind == TY_F32) a.ucomiss(XMM0, XMM1);
            else a.ucomisd(XMM0, XMM1);
            a.setcc(CC_NE, RAX);
            // NaN is truthy (PF=1)
            a.setcc(CC_P, RCX);
            a.or_rr64(RAX, RCX);
        } else {
            a.test_rr64(RAX, RAX);
            a.setcc(CC_NE, RAX);
        }
        return;
    }

    if (!ff && !tf) {
        // Integer/Ptr -> Integer/Ptr
        switch (t.kind) {
            case TY_I8:  a.movsx_rr8(RAX, RAX); break;
            case TY_U8:  a.movzx_rr8(RAX, RAX); break;
            case TY_I16: a.movsx_rr16(RAX, RAX); break;
            case TY_U16: a.movzx_rr16(RAX, RAX); break;
            case TY_I32:
                if (t.is_unsigned) a.mov_rr32(RAX, RAX);
                else a.movsxd_rr(RAX, RAX);
                break;
            case TY_ENUM:
                if (t.size == 1) { if (t.is_unsigned) a.movzx_rr8(RAX, RAX); else a.movsx_rr8(RAX, RAX); }
                else if (t.size == 2) { if (t.is_unsigned) a.movzx_rr16(RAX, RAX); else a.movsx_rr16(RAX, RAX); }
                else if (t.size == 8) { /* already 64-bit */ }
                else { if (t.is_unsigned) a.mov_rr32(RAX, RAX); else a.movsxd_rr(RAX, RAX); }
                break;
            case TY_U32: a.mov_rr32(RAX, RAX); break;
            case TY_I64: case TY_U64: case TY_PTR:
                // Values in RAX are already properly sign/zero extended when loaded/computed!
                break;
            default: break;
        }
        return;
    }

    if (!ff && tf) {
        // Integer -> Float/Double
        if (f.kind == TY_U64) {
            // Unsigned 64-bit -> double/float (handle high bit >= 2^63!)
            a.test_rr64(RAX, RAX);
            uint32_t j_neg = a.jcc_rel32(CC_S);
            if (t.kind == TY_F32) a.cvtsi2ss64(XMM0, RAX);
            else a.cvtsi2sd64(XMM0, RAX);
            uint32_t j_done = a.jmp_rel32();
            a.patch_branch(j_neg, a.pos);
            a.mov_rr64(RCX, RAX);
            a.shr_i64(RAX, 1);
            a.and_ri64(RCX, 1);
            a.or_rr64(RAX, RCX);
            if (t.kind == TY_F32) { a.cvtsi2ss64(XMM0, RAX); a.addss(XMM0, XMM0); }
            else { a.cvtsi2sd64(XMM0, RAX); a.addsd(XMM0, XMM0); }
            a.patch_branch(j_done, a.pos);
        } else {
            if (t.kind == TY_F32) a.cvtsi2ss64(XMM0, RAX);
            else a.cvtsi2sd64(XMM0, RAX);
        }
        return;
    }

    if (ff && !tf) {
        // Float/Double -> Integer
        if (t.kind == TY_U64) {
            // Handle values >= 2^63 cleanly
            if (f.kind == TY_F32) { a.cvtss2sd(XMM0, XMM0); }
            // 2^63 as double = 0x43E0000000000000ULL
            a.mov_ri64(RCX, 0x43E0000000000000ULL);
            a.movq_xr(XMM1, RCX);
            a.ucomisd(XMM0, XMM1);
            uint32_t j_big = a.jcc_rel32(CC_AE);
            a.cvttsd2si64(RAX, XMM0);
            uint32_t j_end = a.jmp_rel32();
            a.patch_branch(j_big, a.pos);
            a.subsd(XMM0, XMM1);
            a.cvttsd2si64(RAX, XMM0);
            a.mov_ri64(RCX, 0x8000000000000000ULL);
            a.xor_rr64(RAX, RCX);
            a.patch_branch(j_end, a.pos);
        } else {
            if (f.kind == TY_F32) a.cvttss2si64(RAX, XMM0);
            else a.cvttsd2si64(RAX, XMM0);
            emit_cast(TID_I64, to_tid);
        }
        return;
    }

    // Float <-> Double
    if (f.kind == TY_F32 && (t.kind == TY_F64 || t.kind == TY_F80)) a.cvtss2sd(XMM0, XMM0);
    else if ((f.kind == TY_F64 || f.kind == TY_F80) && t.kind == TY_F32) a.cvtsd2ss(XMM0, XMM0);
}


// Emit test against 0 and jump if zero (or non-zero)
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ uint32_t FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_branch_cond_slow(uint32_t tid, bool jump_if_zero) {
    if (ty_is_float(env->types[tid])) {
        a.pxor_xx(XMM1, XMM1);
        if (env->types[tid].kind == TY_F32) a.ucomiss(XMM0, XMM1);
        else a.ucomisd(XMM0, XMM1);
        // Note: NaN sets PF=1, ZF=1! For C99, NaN is truthy (non-zero).
        if (jump_if_zero) {
            uint32_t j_nan = a.jcc_rel32(CC_P); // NaN -> do NOT jump (fall through to true!)
            uint32_t j_z   = a.jcc_rel32(CC_E);
            a.patch_branch(j_nan, a.pos);
            return j_z;
        } else {
            // jump if non-zero (NE or P)
            a.setcc(CC_NE, RAX);
            a.setcc(CC_P, RCX);
            a.or_rr64(RAX, RCX);
            a.test_rr64(RAX, RAX);
            return a.jcc_rel32(CC_NE);
        }
    }
    if (env->types[tid].kind == TY_I128 || env->types[tid].kind == TY_U128) {
        a.mov_rm64(RCX, RAX, 8);
        a.mov_rm64(RAX, RAX, 0);
        a.or_rr64(RAX, RCX);
    }
    a.test_rr64(RAX, RAX);
    return a.jcc_rel32(jump_if_zero ? CC_E : CC_NE);
}

template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __forceinline__ uint32_t FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_branch_cond(uint32_t tid, bool jump_if_zero) {
    const TypeRec& t = env->types[tid];
    if (!ty_is_float(t) && t.kind != TY_I128 && t.kind != TY_U128) {
        a.test_rr64(RAX, RAX);
        return a.jcc_rel32(jump_if_zero ? CC_E : CC_NE);
    }
    return emit_branch_cond_slow(tid, jump_if_zero);
}


// Emit symbol address into `dst_reg` (PIE-safe GOTPCREL for userspace, direct PC32 under -mcmodel=kernel/-fno-PIE!)
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_sym_addr(uint8_t dst_reg, uint32_t sid) {
    const SymRec& s = env->syms[sid];
    if (is_kernel_model()) {
        // -mcmodel=kernel: sign-extended 32-bit absolute virtual address (`movq $sym, %dst`, R_X86_64_32S)!
        // Required by early boot (.head.text __startup_64) where RIP is physical while _text/_end are virtual!
        a.mov_sym_32s(dst_reg, sid);
    } else if (s.linkage == LINK_STATIC || (s.is_defined && s.section != SEC_UNDEF)) {
        // Local/defined symbol in this TU -> direct RIP-relative LEA (R_X86_64_PC32)!
        a.lea_rip_reloc(dst_reg, sid, 0, REL_SYM);
    } else {
        // External symbol (e.g., stdout, errno, malloc, external globals) -> PIE-safe GOT load!
        a.mov_rip_got(dst_reg, sid);
    }
}


// Emit double/float constant into XMM0 via immediate register transfer (zero .rodata bloat!)
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ void FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::emit_float_imm(uint64_t dbl_bits, bool is_f32) {
    if (is_f32) {
        double dv; memcpy(&dv, &dbl_bits, 8);
        float fv = (float)dv;
        uint32_t fb; memcpy(&fb, &fv, 4);
        a.mov_ri32(RAX, fb);
        a.movd_xr(XMM0, RAX);
    } else {
        a.mov_ri64(RAX, dbl_bits);
        a.movq_xr(XMM0, RAX);
    }
}


// Helper: detect if [es, ee) is a direct global symbol reference (+ optional struct fields / array index / const offset!)
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::try_extract_global_sym_expr(
    uint32_t es, uint32_t ee, bool allow_deref, uint32_t& out_sid, int64_t& out_add) {
    uint32_t p = es, e = ee;
    out_add = 0;
    if (p >= e) return false;

    // Peel trailing `[const_idx]` or `+ const` / `- const` BEFORE peeling outer parens/casts!
    // Handles `&((const char *)boot_cpu_data.x86_capability)[bit >> 3]` cleanly!
    bool had_outer_amp = false;
    while (p < e && cur.kinds[p] == TK_LPAREN && e > p + 1 && cur.kinds[e - 1] == TK_RPAREN) {
        int d = 0; bool encloses = true;
        for (uint32_t k = p; k < e - 1; k++) {
            if (cur.kinds[k] == TK_LPAREN) d++;
            else if (cur.kinds[k] == TK_RPAREN) { d--; if (d == 0) { encloses = false; break; } }
        }
        if (encloses) { p++; e--; } else break;
    }
    if (p < e && cur.kinds[p] == TK_AMP) { had_outer_amp = true; p++; }

    // Check trailing `[const_expr]` at end of [p, e)
    int64_t trail_brack_idx = 0;
    bool has_trail_brack = false;
    if (had_outer_amp && e > p + 2 && cur.kinds[e - 1] == TK_RBRACK) {
        int bd = 1;
        uint32_t lb = e - 2;
        while (lb > p && bd > 0) {
            if (cur.kinds[lb] == TK_RBRACK) bd++;
            else if (cur.kinds[lb] == TK_LBRACK) { bd--; if (bd == 0) break; }
            lb--;
        }
        if (bd == 0 && cur.kinds[lb] == TK_LBRACK && is_range_pure_const(lb + 1, e - 1, trail_brack_idx)) {
            has_trail_brack = true;
            e = lb;
        }
    }

    // Peel leading parens, `*`, `&`, and type casts `(const char *)`
    uint32_t cast_elem_sz = 0;
    bool stripped = true;
    while (stripped && p < e) {
        stripped = false;
        while (p < e && cur.kinds[p] == TK_LPAREN && e > p + 1 && cur.kinds[e - 1] == TK_RPAREN) {
            int d = 0; bool encloses = true;
            for (uint32_t k = p; k < e - 1; k++) {
                if (cur.kinds[k] == TK_LPAREN) d++;
                else if (cur.kinds[k] == TK_RPAREN) { d--; if (d == 0) { encloses = false; break; } }
            }
            if (encloses) { p++; e--; stripped = true; } else break;
        }
        if ((allow_deref || had_outer_amp) && p < e && cur.kinds[p] == TK_STAR) { p++; stripped = true; continue; }
        if (p < e && cur.kinds[p] == TK_AMP) { had_outer_amp = true; p++; stripped = true; continue; }
        if (p < e && cur.kinds[p] == TK_LPAREN) {
            TokCursor pr{cur.ts, p + 1, e, cur.dscr};
            LocalTypedefTable lt = get_ltabs();
            if (is_type_start(pr, *env, &lt)) {
                uint32_t ctid = parse_type_name(pr, *env, 0, &lt);
                if (pr.match(TK_RPAREN) && pr.pos < e) {
                    if (cast_elem_sz == 0 && env->types[ctid].kind == TY_PTR) {
                        cast_elem_sz = env->types[env->types[ctid].base].size;
                        if (cast_elem_sz == 0) cast_elem_sz = 1;
                    }
                    p = pr.pos;
                    stripped = true;
                    continue;
                }
            }
        }
    }

    if (p < e && cur.kinds[p] == TK_IDENT) {
        uint64_t h = cur.vals[p];
        const char* nm = cur.src + cur.offs[p];
        uint32_t nl = cur.lens[p];
        int32_t li = find_local(h, nm, nl);
        int32_t sid = -1;
        bool from_known_ptr = false;
        if (li >= 0) {
            if (sc->locals[li].kind == 0 && sc->locals[li].known_kind == 2) {
                // Known compile-time global symbol + offset (e.g. inlined param or local ptr init)!
                sid = sc->locals[li].known_sym_id;
                out_add += sc->locals[li].enum_val;
                from_known_ptr = true;
            } else if (sc->locals[li].kind == 1) {
                sid = sc->locals[li].rbp_off;
            } else {
                return false;
            }
        } else {
            sid = tu_find_sym(*env, cur.src, env->sym_hash, h, nm, nl);
        }
        if (sid >= 0 && (env->syms[sid].kind == SYM_VAR || env->syms[sid].kind == SYM_FUNC)) {
            uint32_t ctid = env->syms[sid].type_id;
            p++;
            // Follow `.field` and `[const_idx]`!
            while (p < e) {
                if (cur.kinds[p] == TK_DOT && p + 1 < e && cur.kinds[p + 1] == TK_IDENT) {
                    FieldRec f{}; uint32_t ex = 0;
                    if (tu_find_field(*env, cur.src, ctid, cur.vals[p + 1], cur.src + cur.offs[p + 1], cur.lens[p + 1], f, ex)) {
                        out_add += (int64_t)(f.offset + ex);
                        ctid = f.type_id;
                    }
                    p += 2;
                } else if (cur.kinds[p] == TK_LBRACK) {
                    uint32_t rb = p + 1; int bd = 1;
                    while (rb < e && bd > 0) { if (cur.kinds[rb] == TK_LBRACK) bd++; else if (cur.kinds[rb] == TK_RBRACK) bd--; rb++; }
                    int64_t bidx = 0;
                    if (bd == 0 && is_range_pure_const(p + 1, rb - 1, bidx)) {
                        uint32_t esz = (env->types[ctid].kind == TY_ARRAY || env->types[ctid].kind == TY_PTR) ? env->types[env->types[ctid].base].size : 1;
                        if (env->types[ctid].kind == TY_ARRAY || env->types[ctid].kind == TY_PTR) ctid = env->types[ctid].base;
                        out_add += bidx * (int64_t)(esz ? esz : 1);
                        p = rb;
                    } else return false;
                } else break;
            }
            if (has_trail_brack) {
                uint32_t esz = cast_elem_sz ? cast_elem_sz :
                               ((env->types[ctid].kind == TY_ARRAY || env->types[ctid].kind == TY_PTR) ? env->types[env->types[ctid].base].size : 1);
                out_add += trail_brack_idx * (int64_t)(esz ? esz : 1);
            }
            bool ok_addr = allow_deref || had_outer_amp || from_known_ptr ||
                           env->syms[sid].kind == SYM_FUNC ||
                           (ctid < env->max_types && env->types[ctid].kind == TY_ARRAY);
            if (!ok_addr) return false;
            if (p == e) { out_sid = (uint32_t)sid; return true; }
            if (p + 1 < e && (cur.kinds[p] == TK_PLUS || cur.kinds[p] == TK_MINUS)) {
                int64_t delta = 0;
                if (is_range_pure_const(p + 1, e, delta)) {
                    out_sid = (uint32_t)sid;
                    out_add += (cur.kinds[p] == TK_MINUS) ? -delta : delta;
                    return true;
                }
            }
        }
    }
    return false;
}


// Outlined cold inliner for `is_inline_asm == 1` & `is_inline_asm == 4` (keeps gen_call tiny & low-stack!)
template <typename AsmT, bool ENABLE_INLINE_ASM, bool KERNEL_MODEL>
__device__ __noinline__ bool FuncCompilerT<AsmT, ENABLE_INLINE_ASM, KERNEL_MODEL>::try_gen_call_inline(int32_t direct_sym, int depth, ExprVal& out_val) {
    if constexpr (ENABLE_INLINE_ASM) {
        uint32_t hbs_raw = env->syms[direct_sym].body_start & 0x7FFFFFFFu;
        const TokenStreamSoA* hts = (env->syms[direct_sym].body_start & 0x80000000u)
                                    ? pch_ts : (wave_ts ? wave_ts : cur.ts);
        if (env->syms[direct_sym].type_id < env->max_types &&
            hts && hbs_raw < env->syms[direct_sym].body_end &&
            env->syms[direct_sym].body_end < hts->total_tokens) {
            const SymRec& hs = env->syms[direct_sym];
            const TypeRec& hft = env->types[hs.type_id];
            uint32_t nparams = (hft.kind == TY_FUNC) ? hft.members_count : 0;
            uint32_t arg_s[16], arg_e[16];
            int nargs = 0;
            uint32_t save_call_pos = cur.pos;
            cur.match(TK_LPAREN);
            while (cur.pos < cur.end && cur.kind() != TK_RPAREN && cur.kind() != TK_EOF) {
                uint32_t as = cur.pos;
                int pd = 0, bd = 0;
                while (cur.pos < cur.end) {
                    uint8_t tk = cur.kind();
                    if (tk == TK_LPAREN) pd++;
                    else if (tk == TK_RPAREN) { if (pd == 0) break; pd--; }
                    else if (tk == TK_LBRACE) bd++;
                    else if (tk == TK_RBRACE) { if (bd > 0) bd--; }
                    else if (tk == TK_COMMA && pd == 0 && bd == 0) break;
                    cur.pos++;
                }
                if (nargs < 16) { arg_s[nargs] = as; arg_e[nargs] = cur.pos; nargs++; }
                if (!cur.match(TK_COMMA)) break;
            }
            cur.match(TK_RPAREN);

            // For `is_inline_asm == 4`, ONLY inline at depth 0 if an argument ACTUALLY tested in `if(...)`
            // (`if_param_mask` stored in `hs.val`) is a known compile-time constant!
            bool do_inline = (hs.is_inline_asm == 1);
            bool callee_in_pch = (hs.body_start & 0x80000000u) != 0;
            uint32_t bs_raw = hs.body_start & 0x7FFFFFFFu;
            uint32_t callee_toks = (hs.body_end > bs_raw) ? (hs.body_end - bs_raw) : 0u;
            uint32_t need_ir = callee_toks * 6u + 384u;
            if (!do_inline && hs.is_inline_asm == 4 && inline_depth == 0 && nargs <= 16 &&
                a.pos + need_ir < a.cap) {
                uint32_t pmask = (hs.val != 0) ? (uint32_t)hs.val : 0xFFu;
                for (uint32_t i = 0; i < nparams && (int)i < nargs && i < 16; i++) {
                    if (i < 8u && !(pmask & (1u << i))) continue;
                    int64_t dummy_cv = 0;
                    if (arg_s[i] < arg_e[i] && is_range_const_bool(arg_s[i], arg_e[i], dummy_cv)) {
                        do_inline = true;
                        break;
                    }
                }
            }
            if (!do_inline) {
                cur.pos = save_call_pos;
                return false;
            }
            uint64_t pt_inl0 = (prof && inline_depth == 0) ? clock64() : 0ULL;
            if (prof) {
                if (hs.is_inline_asm == 1) prof->cnt_inl1++;
                else prof->cnt_inl4++;
                prof->toks_inl += callee_toks;
            }
            uint8_t  pknown[16];
            int32_t  pksym[16];
            int64_t  pcval[16];
            int32_t  pslot[16];
            uint32_t ptids[16];
            TokCursor saved_caller = cur;
            for (uint32_t i = 0; i < nparams && i < 16 && (hft.members_start + i) < env->max_params; i++) {
                const FuncParamRec& pr = env->params[hft.members_start + i];
                ptids[i] = pr.type_id;
                const TypeRec& pt = env->types[pr.type_id];
                pslot[i] = alloc_stack(pt.size ? pt.size : 8, pt.align ? pt.align : 8);
                pknown[i] = 0; pksym[i] = -1; pcval[i] = 0;
                if ((int)i < nargs && arg_s[i] < arg_e[i]) {
                    int64_t cv = 0;
                    uint32_t gsid = 0; int64_t gadd = 0;
                    if (!ty_is_agg(pt) && is_range_const_bool(arg_s[i], arg_e[i], cv)) {
                        a.mov_ri64(RAX, (uint64_t)cv);
                        emit_store(pr.type_id, RBP, pslot[i]);
                        pknown[i] = 1;
                        pcval[i] = cv;
                    } else if (!ty_is_agg(pt) && try_extract_global_sym_expr(arg_s[i], arg_e[i], false, gsid, gadd)) {
                        emit_sym_addr(RAX, gsid);
                        if (gadd != 0) a.add_ri64(RAX, (int32_t)gadd);
                        emit_store(pr.type_id, RBP, pslot[i]);
                        pknown[i] = 2;
                        pksym[i] = (int32_t)gsid;
                        pcval[i] = gadd;
                    } else {
                        cur.pos = arg_s[i]; cur.end = arg_e[i];
                        ExprVal av = gen_assign(depth + 1);
                        uint32_t dt = ty_decay(*env, av.type_id);
                        if (!ty_is_agg(pt)) emit_cast(dt, pr.type_id);
                        emit_store(pr.type_id, RBP, pslot[i]);
                    }
                }
            }

            push_scope();
            for (uint32_t i = 0; i < nparams && i < 16 && (hft.members_start + i) < env->max_params; i++) {
                const FuncParamRec& pr = env->params[hft.members_start + i];
                if (pr.name_len > 0) {
                    add_local(pr.name_hash, pr.name_off, pr.name_len, ptids[i], pslot[i], 0, pcval[i], pknown[i], pksym[i]);
                }
            }
            uint32_t saved_ret_tid = ret_tid;
            uint32_t saved_ret_base = num_rets;
            uint32_t saved_fn_lbase = fn_local_base;
            uint32_t saved_inline_id = cur_inline_id;
            int32_t  saved_sret = sret_rbp_off;
            bool     saved_term = stmt_terminated;
            ret_tid = hft.base;
            fn_local_base = num_locals;
            cur_inline_id = ++inline_seq;
            sret_rbp_off = 0;
            const TypeRec& inl_rt = env->types[hft.base];
            bool inl_is_agg = (ty_is_agg(inl_rt) && inl_rt.size > 0);
            int32_t inl_ret_slot = 0;
            SysvClass inl_rc{};
            if (inl_is_agg) {
                inl_ret_slot = alloc_stack(inl_rt.size, inl_rt.align);
                inl_rc = classify_sysv_agg(*env, hft.base);
                if (inl_rc.n_eightbytes == 0) {
                    int32_t sret_ptr_slot = alloc_stack(8, 8);
                    a.lea(RAX, RBP, inl_ret_slot, inl_rt.size);
                    a.mov_mr64(RBP, sret_ptr_slot, RAX);
                    sret_rbp_off = sret_ptr_slot;
                }
            }
            inline_depth++;

            if (callee_in_pch && pch_ts) {
                cur = TokCursor{pch_ts, bs_raw, hs.body_end + 1, cur.dscr};
            } else if (!callee_in_pch && wave_ts) {
                cur = TokCursor{wave_ts, bs_raw, hs.body_end + 1, cur.dscr};
            } else {
                cur.pos = bs_raw;
                cur.end = hs.body_end + 1;
            }
            const_memo_epoch++;
            const_local_gen++;
            gen_stmt(depth + 1);
            const_memo_epoch++;
            const_local_gen++;

            inline_depth--;
            uint32_t inline_end = a.pos;
            for (uint32_t ri = saved_ret_base; ri < num_rets; ri++) {
                a.patch_branch(sc->ret_patches[ri], inline_end);
            }
            if (inl_is_agg) {
                if (inl_rc.n_eightbytes > 0) {
                    int gp_r = 0, fp_r = 0;
                    if (inl_rc.lo == SYSV_INT) { a.mov_mr64(RBP, inl_ret_slot, gp_r == 0 ? RAX : RDX); gp_r++; }
                    else if (inl_rc.lo == SYSV_SSE) { a.movsd_mx(RBP, inl_ret_slot, (uint8_t)fp_r++); }
                    if (inl_rc.n_eightbytes == 2) {
                        if (inl_rc.hi == SYSV_INT) { a.mov_mr64(RBP, inl_ret_slot + 8, gp_r == 0 ? RAX : RDX); gp_r++; }
                        else if (inl_rc.hi == SYSV_SSE) { a.movsd_mx(RBP, inl_ret_slot + 8, (uint8_t)fp_r++); }
                    }
                }
                a.lea(RAX, RBP, inl_ret_slot, inl_rt.size);
            }
            num_rets = saved_ret_base;
            ret_tid = saved_ret_tid;
            fn_local_base = saved_fn_lbase;
            cur_inline_id = saved_inline_id;
            sret_rbp_off = saved_sret;
            stmt_terminated = saved_term;
            pop_scope(false, !inl_is_agg);
            cur = saved_caller;
            if (prof && inline_depth == 0) prof->clk_inline += (clock64() - pt_inl0);
            out_val = {hft.base, false, 0, 0};
            return true;
        }
    }
    return false;
}

