#pragma once
#include "frontend/preprocess/pp_expand_common.cuh"

// ============================================================
// Outlined Cold Helpers + Explicit-Stack Iterative Macro Expander (k_pp_expand_misses)
// Eliminates 231KB mutual recursion & ~300 local-memory ABI spills per macro call!
// ============================================================
inline __device__ __noinline__ bool pp_slice_needs_expand_ni(
    const char* s, uint32_t len,
    const uint32_t* bloom, const uint32_t* gbloom, PpDepLog* deps)
{
    return pp_slice_needs_expand<false>(s, len, bloom, gbloom, false, nullptr, nullptr, deps);
}

inline __device__ __noinline__ bool pp_emit_special_builtin_ni(
    PpExpCtx& ctx, uint32_t cur_line, const char* id, uint32_t ilen, uint32_t pos_i, PpOutBuf& out)
{
    if (ilen == 8 && dev_streq_cstr(id, 8, "__LINE__")) {
        ctx.used_dynamic_builtin = true;
        out.put_uint(cur_line);
        return true;
    }
    if (ilen == 8 && dev_streq_cstr(id, 8, "__FILE__")) {
        ctx.used_dynamic_builtin = true;
        out.putc('"');
        const GpuVfs& vfs = *ctx.vfs;
        if (ctx.file_id >= 0 && ctx.file_id < (int32_t)vfs.num_files) {
            const VfsFileEntry& f = vfs.d_files[ctx.file_id];
            out.puts(vfs.d_paths + f.path_off, f.path_len);
        } else if (ctx.file_id <= -2 && ctx.sh && ctx.sh->vfiles && ctx.sh->vfile_text) {
            uint32_t vid = (uint32_t)(-ctx.file_id - 2);
            if (vid < ctx.sh->vfile_cap) {
                PpVFileEntry vf = ctx.sh->vfiles[vid];
                out.puts(ctx.sh->vfile_text + vf.off, vf.len);
            }
        }
        out.putc('"');
        return true;
    }
    if (ilen == 14 && dev_streq_cstr(id, 14, "__GPUCC_STEM__")) {
        ctx.used_dynamic_builtin = true;
        out.putc('"');
        const GpuVfs& vfs = *ctx.vfs;
        if (ctx.file_id >= 0 && ctx.file_id < (int32_t)vfs.num_files) {
            const VfsFileEntry& f = vfs.d_files[ctx.file_id];
            const char* p = vfs.d_paths + f.path_off;
            uint32_t s0 = 0, e0 = f.path_len;
            for (uint32_t q = 0; q < f.path_len; q++) if (p[q] == '/') s0 = q + 1;
            for (uint32_t q = f.path_len; q > s0; q--) if (p[q - 1] == '.') { e0 = q - 1; break; }
            for (uint32_t q = s0; q < e0; q++) out.putc(p[q] == '-' ? '_' : p[q]);
        }
        out.putc('"');
        return true;
    }
    if (ilen == 11 && dev_streq_cstr(id, 11, "__COUNTER__")) {
        ctx.used_dynamic_builtin = true;
        out.put_uint(cur_line * 31u + pos_i);
        return true;
    }
    return false;
}

inline __device__ __noinline__ void pp_emit_macro_arg_diag_ni(
    PpExpCtx& ctx, const VfsMacroDef& m, uint32_t cur_line, uint32_t rel_off, int nargs, bool too_few)
{
    const GpuDiagArena& diag = ctx.sh->diag;
    if (!diag.d_recs) return;
    if (ctx.deps) ctx.deps->overflow = true;
    int32_t idx = diag_alloc_slot(diag.d_recs, diag.d_cnt, diag.cap);
    if (idx < 0) return;
    GpuDiagRec& r = diag.d_recs[idx];
    r.tu_id         = ctx.tu_id;
    r.raw_file_id   = ctx.file_id;
    r.byte_off      = (ctx.chunk_src_off != UINT32_MAX && rel_off != UINT32_MAX) ? (ctx.chunk_src_off + rel_off) : 0u;
    r.tok_len       = (m.name_len > 0u) ? m.name_len : 1u;
    r.line_override = cur_line;
    r.col_override  = 0u;
    r.severity      = DIAG_ERROR;
    r.stage         = DSTG_PP_RAW;
    r.code          = 0;
    uint32_t pos    = 0;
    r.msg[0]        = '\0';
    diag_buf_put_cstr(r.msg, sizeof(r.msg), pos, "macro '");
    diag_buf_put_slice(r.msg, sizeof(r.msg), pos, ctx.sh->text + m.name_off, m.name_len, 40u);
    if (too_few) {
        diag_buf_put_cstr(r.msg, sizeof(r.msg), pos, "' requires ");
        diag_buf_put_i64(r.msg, sizeof(r.msg), pos, (int64_t)m.num_params);
        diag_buf_put_cstr(r.msg, sizeof(r.msg), pos, " arguments, but only ");
        diag_buf_put_i64(r.msg, sizeof(r.msg), pos, (int64_t)nargs);
        diag_buf_put_cstr(r.msg, sizeof(r.msg), pos, " given: too few arguments");
    } else {
        diag_buf_put_cstr(r.msg, sizeof(r.msg), pos, "' passed ");
        diag_buf_put_i64(r.msg, sizeof(r.msg), pos, (int64_t)nargs);
        diag_buf_put_cstr(r.msg, sizeof(r.msg), pos, " arguments, but takes just ");
        diag_buf_put_i64(r.msg, sizeof(r.msg), pos, (int64_t)m.num_params);
        diag_buf_put_cstr(r.msg, sizeof(r.msg), pos, ": too many arguments");
    }
}

inline __device__ __noinline__ void pp_emit_unterminated_bcom_diag_ni(
    PpExpCtx& ctx, uint32_t cur_line, uint32_t start_i)
{
    const GpuDiagArena& diag = ctx.sh->diag;
    if (!diag.d_recs) return;
    if (ctx.deps) ctx.deps->overflow = true;
    uint32_t byte_off = (ctx.chunk_src_off != UINT32_MAX) ? (ctx.chunk_src_off + start_i) : 0u;
    diag_emit_raw(diag.d_recs, diag.d_cnt, diag.cap, ctx.tu_id, DIAG_ERROR, DSTG_PP_RAW,
                  ctx.file_id, byte_off, 2u, cur_line, 0u, "unterminated /* comment");
}

inline __device__ __noinline__ bool pp_skip_block_comment_ni(
    const char* in, uint32_t in_len, uint32_t& i, uint32_t& cur_line, PpOutBuf& out)
{
    i += 2;
    out.putc(' ');
    uint32_t nl_cnt = 0;
    bool closed = false;
    while (i + 1 < in_len) {
        if (i + 9 < in_len && (((uintptr_t)(in + i) & 7u) == 0u)) {
            while (i + 9 < in_len) {
                uint64_t w = *(const uint64_t*)(in + i);
                uint64_t x1 = w ^ 0x2A2A2A2A2A2A2A2AULL;
                uint64_t m1 = ~(((x1 & 0x7F7F7F7F7F7F7F7FULL) + 0x7F7F7F7F7F7F7F7FULL) | x1 | 0x7F7F7F7F7F7F7F7FULL);
                if (m1 != 0ULL) {
                    uint64_t x3 = w ^ 0x2F2F2F2F2F2F2F2FULL;
                    uint64_t m3 = ~(((x3 & 0x7F7F7F7F7F7F7F7FULL) + 0x7F7F7F7F7F7F7F7FULL) | x3 | 0x7F7F7F7F7F7F7F7FULL);
                    if (m3 != 0ULL || in[i + 8] == '/') break;
                }
                uint64_t x2 = w ^ 0x0A0A0A0A0A0A0A0AULL;
                uint64_t m2 = ~(((x2 & 0x7F7F7F7F7F7F7F7FULL) + 0x7F7F7F7F7F7F7F7FULL) | x2 | 0x7F7F7F7F7F7F7F7FULL);
                if (m2 != 0ULL) nl_cnt += (uint32_t)__popcll(m2);
                i += 8;
            }
        }
        char ch = in[i];
        if (ch == '*' && in[i + 1] == '/') { i += 2; closed = true; break; }
        if (ch == '\n') nl_cnt++;
        i++;
    }
    if (!closed) {
        while (i < in_len) { if (in[i] == '\n') nl_cnt++; i++; }
    }
    if (nl_cnt > 0) {
        cur_line += nl_cnt;
        uint32_t can = (out.len < out.cap) ? (out.cap - out.len) : 0u;
        uint32_t wr = (nl_cnt < can) ? nl_cnt : can;
        for (uint32_t q = 0; q < wr; q++) out.buf[out.len + q] = '\n';
        if (nl_cnt > can) out.overflow = true;
        out.len += nl_cnt;
    }
    return closed;
}

inline __device__ __noinline__ void pp_resolve_call_wrapper_ni(
    PpExpCtx& ctx, int32_t mid, const VfsMacroDef& m,
    const int32_t* eff_hs, int eff_hs_len,
    const VfsMacroDef*& out_const_m, int8_t& out_paren_mode)
{
    const PpTuState& st = *ctx.st;
    const PpVfsShared& sh = *ctx.sh;
    const uint32_t* bloom = ctx.bloom;
    uint32_t epoch = ctx.epoch;
    int32_t cmid = mid;
    for (int hop = 0; hop < 6; hop++) {
        const VfsMacroDef& cm = sh.defs[st.macros[cmid].def_id];
        const char* cn = sh.text + cm.body_off + cm.paste_sfx_off;
        uint32_t cl = cm.paste_sfx_len;
        uint64_t ch = fnv1a_hash(cn, cl);
        int32_t nmid = (bloom_test(bloom, PP_BLOOM_MASK, ch) &&
                        st.hash_head[(uint32_t)(ch & (st.hash_cap - 1))] != PP_HASH_EMPTY)
                       ? pp_find_macro_epoch(st, sh, cn, cl, ch, epoch) : -1;
        if (nmid < 0 || nmid == cmid || hideset_contains(eff_hs, eff_hs_len, nmid)) break;
        const VfsMacroDef& nm = sh.defs[st.macros[nmid].def_id];
        if (nm.num_params < 0) break;
        if (nm.flags & VMD_FUNC_CONST) {
            if (ctx.deps) {
                int32_t rmid = mid;
                for (int rh = 0; rh <= hop; rh++) {
                    const VfsMacroDef& rm = sh.defs[st.macros[rmid].def_id];
                    const char* rn = sh.text + rm.body_off + rm.paste_sfx_off;
                    uint32_t rl = rm.paste_sfx_len;
                    uint64_t rh_h = fnv1a_hash(rn, rl);
                    int32_t rnmid = pp_find_macro_epoch(st, sh, rn, rl, rh_h, epoch);
                    if (rnmid < 0) break;
                    ctx.deps->record(rh_h, st.macros[rnmid].def_id);
                    rmid = rnmid;
                }
            }
            out_const_m = &nm;
            return;
        }
        if (hop == 0 && (nm.extra_flags & VMDX_PAREN_ARG) && m._pad_vmd > 0 &&
            nm.paste_sfx_off == (uint8_t)(m._pad_vmd - 1u)) {
            if (ctx.deps) ctx.deps->record(ch, st.macros[nmid].def_id);
            out_paren_mode = (int8_t)nm.paste_sfx_len;
            return;
        }
        if (!(nm.flags & VMD_CALL_WRAPPER)) break;
        cmid = nmid;
    }
}

inline __device__ __noinline__ uint32_t pp_skip_func_const_args_ni(
    const char* in, uint32_t in_len, uint32_t& k, int* out_nargs = nullptr)
{
    k++;
    int pd = 1;
    uint32_t alines = 0;
    int commas = 0;
    bool has_non_ws = false;
    while (k < in_len && pd > 0) {
        char ac = in[k];
        if (ac == '\n') { alines++; k++; continue; }
        if (ac == '\\' && k + 1 < in_len && in[k + 1] == '\n') { alines++; k += 2; continue; }
        if (ac == '/' && k + 1 < in_len && in[k + 1] == '/') {
            k += 2; while (k < in_len && in[k] != '\n') k++; continue;
        }
        if (ac == '/' && k + 1 < in_len && in[k + 1] == '*') {
            k += 2;
            while (k + 1 < in_len && !(in[k] == '*' && in[k + 1] == '/')) {
                if (in[k] == '\n') alines++;
                k++;
            }
            if (k + 1 < in_len) k += 2;
            continue;
        }
        if (ac == '"' || ac == '\'') {
            has_non_ws = true;
            char q = ac; k++;
            while (k < in_len && in[k] != q) {
                if (in[k] == '\\' && k + 1 < in_len) { if (in[k + 1] == '\n') alines++; k += 2; }
                else { if (in[k] == '\n') alines++; k++; }
            }
            if (k < in_len) k++;
            continue;
        }
        if (ac == '(') { has_non_ws = true; pd++; }
        else if (ac == ')') pd--;
        else if (ac == ',' && pd == 1) commas++;
        else if (!is_space_ch((unsigned char)ac)) has_non_ws = true;
        k++;
    }
    if (out_nargs) {
        *out_nargs = (commas > 0) ? (commas + 1) : (has_non_ws ? 1 : 0);
    }
    return alines;
}

inline __device__ __noinline__ bool pp_try_paste_suffix_ni(
    const VfsMacroDef& m, const PpVfsShared& sh,
    const char* arg_buf, uint32_t aoff, uint32_t alen, PpOutBuf& out)
{
    const char* a = arg_buf + aoff;
    uint32_t al = alen;
    while (al > 0 && is_space_ch((unsigned char)*a)) { a++; al--; }
    while (al > 0 && is_space_ch((unsigned char)a[al - 1])) al--;
    if (al > 0 && is_digit_ch((unsigned char)a[0])) {
        for (uint32_t q = 1; q < al; q++) {
            if (!is_ident_cont_ch((unsigned char)a[q])) return false;
        }
        out.puts(a, al);
        out.puts(sh.text + m.body_off + m.paste_sfx_off, m.paste_sfx_len);
        return true;
    }
    return false;
}

inline __device__ __noinline__ uint32_t pp_check_pre_exp_mask_ni(
    const char* in, const PpSpanSkip* skips, int sk_idx, int num_skips,
    const uint32_t* arg_off, const uint32_t* arg_len, int nargs)
{
    uint32_t mask = 0u;
    int lim_a = (nargs < 32) ? nargs : 32;
    for (int ai = 0; ai < lim_a; ai++) {
        uint32_t ts = arg_off[ai];
        uint32_t te = ts + arg_len[ai];
        while (ts < te && is_space_ch((unsigned char)in[ts])) ts++;
        while (te > ts && is_space_ch((unsigned char)in[te - 1])) te--;
        if (te >= ts + 32u) {
            for (int si = sk_idx; si < num_skips; si++) {
                if (skips[si].s <= ts && te <= skips[si].e) { mask |= (1u << ai); break; }
                if (skips[si].s > ts) break;
            }
        }
    }
    return mask;
}

inline __device__ __noinline__ uint64_t pp_build_param_fchar_mask_ni(const VfsMacroDef& m, const PpVfsShared& sh) {
    uint64_t mask = 0ULL;
    if (m.num_params >= 0) {
        int tot = m.num_params + (m.has_named_va ? 1 : 0);
        for (int k = 0; k < tot; k++) {
            unsigned char fc = (unsigned char)sh.text[sh.params[m.param_start + k].off];
            mask |= (1ULL << (fc & 63u));
        }
        if (m.is_variadic) mask |= (1ULL << ('_' & 63u));
    }
    return mask;
}

enum PpIterKind : uint8_t {
    ITF_SCAN  = 0,
    ITF_SUBST = 1,
    ITF_NRSEG = 2,
};

enum PpPopAction : uint8_t {
    POP_ROOT         = 0,
    POP_OBJ_DONE     = 1,
    POP_FUNC_DONE    = 2,
    POP_PAREN_DONE   = 3,
    POP_SUBST_ARG    = 4,
    POP_NRSEG_ARG    = 5,
    POP_TRAIL_DONE   = 6,
    POP_NRSEG_DONE   = 7,
    POP_VA_OPT_CHECK = 8,
    POP_VA_OPT_SUBST = 9,
    POP_VA_OPT_STR   = 10,
};

enum PpCallFlags : uint8_t {
    CF_NO_TRAIL   = 1 << 0,
    CF_USE_CC     = 1 << 1,
    CF_TINY_CC    = 1 << 2,
    CF_PREV_DYN   = 1 << 3,
    CF_PAREN_WRAP = 1 << 4,
};

static constexpr int PP_ITER_MAX_STK = 20;

// Compact <=200B explicit stack frame (20 * 200 = 4,000B -> 16 blocks = 64,000B <= 64KB SMEM, keeping 64KB L1/SM!)
struct PpIterFrame {
    const char* in;
    const int32_t* hs;
    PpOutBuf out;
    uint32_t cur_line;
    uint32_t scr_mark;
    uint32_t i;
    uint32_t in_len;
    int16_t  hs_len;
    uint8_t  kind;
    uint8_t  pop_act;
    uint8_t  depth;
    uint8_t  sub_flags; // bit0=has_hash, bit1=prev_was_paste, bit2=has_scr_mark
    uint16_t _pad0;

    union {
        struct {
            const PpSpanSkip* skips;
            const int32_t* call_eff_hs;
            uint64_t call_cc_h1, call_cc_h2;
            uint64_t call_prev_eb[4];
            uint32_t next_sk_s;
            int32_t  last_fmid;
            uint32_t last_farg_s, last_farg_l, last_fout_s, last_fout_l, last_fline;
            int32_t  call_mid;
            uint32_t call_def_id;
            uint32_t call_out_mark, call_body_s;
            uint32_t call_arg_mark, call_alias_mark;
            uint32_t call_raw_as, call_raw_al;
            uint16_t call_arg_lines;
            int16_t  call_eff_hs_len;
            int16_t  call_prev_mhs;
            uint8_t  num_skips;
            uint8_t  sk_idx;
            uint8_t  call_cc_slot;
            uint8_t  call_flags;
            uint8_t  trail_cnt;
        } scan;

        struct {
            const char*     arg_buf;
            const uint32_t* arg_off;
            const uint32_t* arg_len;
            PpSpanSkip*     skips;
            uint64_t        p_fchar_mask;
            int32_t  mid;
            uint32_t def_id;
            uint32_t pre_exp_mask;
            uint32_t arg_memo_off[6];
            uint32_t arg_memo_len[6];
            uint32_t arg_s0;
            uint32_t post_j;
            uint32_t s_aoff0, s_alen0; // inline storage for fast 1-param arg so no scratch needed!
            int16_t  nargs;
            uint8_t  cur_pidx;
            uint8_t  n_skips;
            uint8_t  arg_memo_st[6];
        } subst;

        struct {
            const char*     arg_buf;
            const uint32_t* arg_off;
            const uint32_t* arg_len;
            uint32_t nr_seg_off;
            uint32_t def_id;
            uint32_t p_off[6]; // if p_st==1 -> offset in arg_buf; if p_st==2 -> offset in out.buf
            uint32_t p_len[6];
            uint32_t arg_s0;
            uint32_t s_aoff0, s_alen0;
            int16_t  nargs;
            uint8_t  cur_pidx;
            uint8_t  p_st[6];
        } nrseg;
    } u;
};
static_assert(sizeof(PpIterFrame) <= 200u, "PpIterFrame must be <= 200B for 16 blocks/SM in 64KB SMEM");

// Outlined helper: push macro body frame (ITF_NRSEG or ITF_SUBST) onto stk[parent_sp + 1]
// Eliminates 3x lambda inlining (~50KB SASS!) inside pp_expand_iter!
inline __device__ __noinline__ bool pp_iter_start_macro_body_ni(
    PpExpCtx& ctx, PpIterFrame* stk, int parent_sp, uint8_t pop_act, uint32_t cur_line, int32_t mid,
    const char* arg_buf, const uint32_t* arg_off, const uint32_t* arg_len, int nargs,
    uint32_t s_aoff0, uint32_t s_alen0, bool use_inline_1p,
    PpOutBuf& dst_out, const int32_t* eff_hs, int eff_hs_len,
    uint8_t depth, uint32_t pre_exp_mask)
{
    const PpTuState&   st  = *ctx.st;
    const PpVfsShared& sh  = *ctx.sh;
    PpScratch&         scr = *ctx.scr;

    uint32_t def_id = st.macros[mid].def_id;
    const VfsMacroDef& m = sh.defs[def_id];
    if (m.body_len == 0) return false;

    if ((m.flags & VMD_PASTE_SUFFIX) && nargs >= 1) {
        uint32_t a0o = use_inline_1p ? s_aoff0 : arg_off[0];
        uint32_t a0l = use_inline_1p ? s_alen0 : arg_len[0];
        if (pp_try_paste_suffix_ni(m, sh, arg_buf, a0o, a0l, dst_out)) return false;
    }

    if ((m.flags & VMD_FUNC_NO_RESCAN) && sh.nr_segs && m.nr_seg_cnt > 0) {
        if (parent_sp + 1 >= PP_ITER_MAX_STK) return false;
        PpIterFrame& nf = stk[parent_sp + 1];
        nf.kind = ITF_NRSEG; nf.pop_act = pop_act; nf.depth = depth; nf.sub_flags = 0;
        nf.cur_line = cur_line; nf.scr_mark = 0; nf.i = 0; nf.in_len = m.nr_seg_cnt;
        nf.in = sh.text + m.body_off; nf.out = dst_out; nf.hs = eff_hs; nf.hs_len = (int16_t)eff_hs_len;
        nf.u.nrseg.nr_seg_off = m.nr_seg_off;
        nf.u.nrseg.def_id     = def_id;
        nf.u.nrseg.arg_buf    = arg_buf;
        nf.u.nrseg.s_aoff0    = s_aoff0;
        nf.u.nrseg.s_alen0    = s_alen0;
        nf.u.nrseg.arg_off    = use_inline_1p ? &nf.u.nrseg.s_aoff0 : arg_off;
        nf.u.nrseg.arg_len    = use_inline_1p ? &nf.u.nrseg.s_alen0 : arg_len;
        nf.u.nrseg.nargs      = (int16_t)nargs;
        for (int k = 0; k < 6; k++) nf.u.nrseg.p_st[k] = 0;
        return true;
    }

    if (m.num_params < 0 && !(m.flags & VMD_HAS_HASH)) {
        if (parent_sp + 1 >= PP_ITER_MAX_STK) return false;
        uint32_t smark = scr.mark();
        uint32_t hcap = 0;
        int32_t* new_hs = (int32_t*)scr.alloc(PP_MAX_HIDESET * sizeof(int32_t), hcap);
        const int32_t* rescan_hs = eff_hs;
        int rescan_hs_len = eff_hs_len;
        if (hcap >= PP_MAX_HIDESET * sizeof(int32_t)) {
            for (int k = 0; k < eff_hs_len && k < PP_MAX_HIDESET; k++) new_hs[k] = eff_hs[k];
            if (rescan_hs_len < (int)PP_MAX_HIDESET) new_hs[rescan_hs_len++] = mid;
            rescan_hs = new_hs;
        }
        PpIterFrame& sf = stk[parent_sp + 1];
        sf.kind      = ITF_SCAN;
        sf.pop_act   = pop_act;
        sf.depth     = depth + 1u;
        sf.sub_flags = 4u;
        sf.cur_line  = cur_line;
        sf.scr_mark  = smark;
        sf.i         = 0u;
        sf.in_len    = m.body_len;
        sf.in        = sh.text + m.body_off;
        sf.out       = dst_out;
        sf.hs        = rescan_hs;
        sf.hs_len    = (int16_t)rescan_hs_len;
        sf.u.scan.skips     = nullptr;
        sf.u.scan.num_skips = 0;
        sf.u.scan.sk_idx    = 0;
        sf.u.scan.next_sk_s = UINT32_MAX;
        sf.u.scan.last_fmid = -1;
        sf.u.scan.last_fout_l = 0;
        return true;
    }

    if (parent_sp + 1 >= PP_ITER_MAX_STK) return false;
    uint32_t smark = scr.mark();
    uint32_t arg_bytes = 0;
    if (use_inline_1p) arg_bytes = s_alen0;
    else { for (int k = 0; k < nargs; k++) arg_bytes += arg_len[k]; }
    uint32_t avail = (scr.pos < scr.cap) ? (scr.cap - scr.pos) : 0u;
    uint32_t want  = m.body_len * 2u + arg_bytes * 4u + 65536u;
    if (want > 196608u) want = 196608u;
    if (avail > 8192u && want > (avail * 3u) / 4u) want = (avail * 3u) / 4u;
    uint32_t sub_cap = 0;
    char* sub_buf = scr.alloc(want, sub_cap);
    if (sub_cap < 16u) { scr.restore(smark); return false; }

    PpIterFrame& sf = stk[parent_sp + 1];
    sf.kind      = ITF_SUBST;
    sf.pop_act   = pop_act;
    sf.depth     = depth;
    sf.sub_flags = ((m.flags & VMD_HAS_HASH) ? 1u : 0u) | 4u;
    sf.cur_line  = cur_line;
    sf.scr_mark  = smark;
    sf.i         = 0u;
    sf.in_len    = m.body_len;
    sf.in        = sh.text + m.body_off;
    sf.out       = PpOutBuf{sub_buf, sub_cap - 1u, 0u, false};
    sf.hs        = eff_hs;
    sf.hs_len    = (int16_t)eff_hs_len;
    sf.u.subst.mid          = mid;
    sf.u.subst.def_id       = def_id;
    sf.u.subst.arg_buf      = arg_buf;
    sf.u.subst.s_aoff0      = s_aoff0;
    sf.u.subst.s_alen0      = s_alen0;
    sf.u.subst.arg_off      = use_inline_1p ? &sf.u.subst.s_aoff0 : arg_off;
    sf.u.subst.arg_len      = use_inline_1p ? &sf.u.subst.s_alen0 : arg_len;
    sf.u.subst.nargs        = (int16_t)nargs;
    sf.u.subst.n_skips      = 0u;
    sf.u.subst.pre_exp_mask = pre_exp_mask;
    sf.u.subst.p_fchar_mask = pp_build_param_fchar_mask_ni(m, sh);
    sf.u.subst.skips        = nullptr;
    for (int k = 0; k < 6; k++) sf.u.subst.arg_memo_st[k] = 0;
    return true;
}

// Outlined cold helper: attempt 1 hop of C99 trailing `(` chain
inline __device__ __noinline__ bool pp_iter_try_trail_hop_ni(PpExpCtx& ctx, PpIterFrame* stk, int parent_sp) {
    const PpTuState&   st    = *ctx.st;
    const PpVfsShared& sh    = *ctx.sh;
    const uint32_t*    bloom = ctx.bloom;
    PpScratch&         scr   = *ctx.scr;
    uint32_t           epoch = ctx.epoch;
    uint32_t           hmask = st.hash_cap - 1u;

    PpIterFrame& pf = stk[parent_sp];
    if (pf.u.scan.trail_cnt >= 8u || pf.i >= pf.in_len || pf.out.len <= pf.u.scan.call_out_mark || pf.out.overflow) return false;
    uint32_t pk = pf.i;
    while (pk < pf.in_len && is_space_ch((unsigned char)pf.in[pk])) pk++;
    if (pk >= pf.in_len || pf.in[pk] != '(') return false;
    uint32_t te = pf.out.len;
    while (te > pf.u.scan.call_out_mark && is_space_ch((unsigned char)pf.out.buf[te - 1])) te--;
    uint32_t ts = te;
    while (ts > pf.u.scan.call_out_mark && is_ident_cont_ch((unsigned char)pf.out.buf[ts - 1])) ts--;
    if (ts >= te || !is_ident_start_ch((unsigned char)pf.out.buf[ts])) return false;
    uint32_t tlen = te - ts;
    uint64_t th = fnv1a_hash(pf.out.buf + ts, tlen);
    int32_t tmid = (bloom_test(bloom, PP_BLOOM_MASK, th) &&
                    st.hash_head[(uint32_t)(th & hmask)] != PP_HASH_EMPTY)
                   ? pp_find_macro_epoch(st, sh, pf.out.buf + ts, tlen, th, epoch) : -1;
    if (tmid < 0 || hideset_contains(pf.u.scan.call_eff_hs, pf.u.scan.call_eff_hs_len, tmid)) return false;
    const VfsMacroDef& tm = sh.defs[st.macros[tmid].def_id];
    if (tm.num_params < 0) return false;
    if (ctx.deps) ctx.deps->record(th, st.macros[tmid].def_id);
    pf.out.len = ts;
    uint32_t ck = pk + 1u;
    uint32_t cam = scr.mark();
    uint32_t cac = 0;
    uint32_t need_a = (uint32_t)(tm.num_params + 2);
    if (need_a < 8u) need_a = 8u;
    if (need_a > PP_MAX_PARAMS + 2u) need_a = PP_MAX_PARAMS + 2u;
    uint32_t* caa = (uint32_t*)scr.alloc(need_a * 2u * sizeof(uint32_t), cac);
    int cma = (int)(cac / (2u * sizeof(uint32_t)));
    if (cma > (int)(PP_MAX_PARAMS + 1)) cma = (int)(PP_MAX_PARAMS + 1);
    uint32_t calines = 0;
    int cna = (cma > 0) ? pp_collect_func_args(pf.in, pf.in_len, ck, tm, caa, caa + cma, cma, calines) : 0;
    pf.u.scan.call_arg_mark = cam;
    pf.u.scan.call_arg_lines += calines;
    pf.u.scan.trail_cnt++;
    pf.i = ck;
    if (pp_iter_start_macro_body_ni(ctx, stk, parent_sp, POP_TRAIL_DONE, pf.cur_line, tmid,
                                    pf.in, caa, caa + cma, cna, 0u, 0u, false,
                                    pf.out, pf.u.scan.call_eff_hs, pf.u.scan.call_eff_hs_len,
                                    pf.depth + 1u, 0u)) {
        return true;
    }
    scr.restore(cam);
    return false;
}

// Outlined cold helper: handle `#` and `##` inside ITF_SUBST
inline __device__ __noinline__ void pp_iter_subst_hash_ni(
    const VfsMacroDef& m, const PpVfsShared& sh,
    const char* body, uint32_t blen, uint32_t& i,
    PpIterFrame& f, bool& prev_was_paste)
{
    if (i + 1 < blen && body[i + 1] == '#') {
        i += 2;
        while (i < blen && (body[i] == ' ' || body[i] == '\t')) i++;
        if (!(f.sub_flags & 8u)) {
            while (f.out.len > 0 && f.out.len <= f.out.cap &&
                   (f.out.buf[f.out.len - 1] == ' ' || f.out.buf[f.out.len - 1] == '\t')) f.out.len--;
        }
        if (m.is_variadic && f.out.len > 0 && f.out.len <= f.out.cap && f.out.buf[f.out.len - 1] == ',' &&
            i < blen && is_ident_start_ch((unsigned char)body[i])) {
            uint32_t j = i;
            while (j < blen && is_ident_cont_ch((unsigned char)body[j])) j++;
            int pidx = pp_find_param_idx(m, sh, body + i, j - i, fnv1a_hash(body + i, j - i));
            if (pidx == m.num_params) {
                bool va_empty = (pidx >= f.u.subst.nargs);
                if (!va_empty) {
                    uint32_t k = 0;
                    while (k < f.u.subst.arg_len[pidx] && is_space_ch((unsigned char)f.u.subst.arg_buf[f.u.subst.arg_off[pidx] + k])) k++;
                    if (k == f.u.subst.arg_len[pidx]) va_empty = true;
                }
                if (va_empty) { f.out.len--; i = j; prev_was_paste = false; f.sub_flags &= ~8u; return; }
            }
        }
        prev_was_paste = true;
        return;
    }
    prev_was_paste = false;
    f.sub_flags &= ~8u;
    if (m.num_params >= 0) {
        i++;
        while (i < blen && (body[i] == ' ' || body[i] == '\t')) i++;
        if (i < blen && is_ident_start_ch((unsigned char)body[i])) {
            uint32_t j = i;
            while (j < blen && is_ident_cont_ch((unsigned char)body[j])) j++;
            int pidx = pp_find_param_idx(m, sh, body + i, j - i, fnv1a_hash(body + i, j - i));
            if (pidx >= 0) {
                bool v = (pidx < f.u.subst.nargs);
                pp_emit_arg_stringified(f.u.subst.arg_buf, v ? f.u.subst.arg_off[pidx] : 0u, v ? f.u.subst.arg_len[pidx] : 0u, v, f.out);
                i = j; return;
            }
        }
        f.out.putc('#');
        return;
    }
    f.out.putc('#');
    i++;
}

// Inline fast copy: ALWAYS 4-byte aligned destination stores + __funnelshift_r for ALL relative alignments (0,1,2,3)!
// Uses __restrict__ + __ldg so ptxas pipelines multiple LDGs in flight -> 3x-5x faster on ITF_NRSEG / PpSpanSkip / PpCallCache!
__device__ __forceinline__ void pp_out_puts_fast(PpOutBuf& out, const char* __restrict__ s, uint32_t len) {
    char* __restrict__ ob = out.buf;
    uint32_t oc = out.cap;
    uint32_t ol = out.len;
    if (ol + len <= oc) {
        char* __restrict__ dp = ob + ol;
        if (len >= 8u) {
            uint32_t k = 0;
            while (((uintptr_t)(dp + k) & 3u) != 0u) { dp[k] = __ldg(s + k); k++; }
            uint32_t rem = len - k;
            uint32_t n4  = rem >> 2;
            uint32_t* __restrict__ d4 = (uint32_t*)(dp + k);
            const char* __restrict__ sp = s + k;
            uint32_t smis = (uint32_t)((uintptr_t)sp & 3u);
            if (smis == 0u) {
                const uint32_t* __restrict__ s4 = (const uint32_t*)sp;
                uint32_t j = 0;
                for (; j + 1u < n4; j += 2u) {
                    uint32_t w0 = __ldg(s4 + j);
                    uint32_t w1 = __ldg(s4 + j + 1u);
                    d4[j]      = w0;
                    d4[j + 1u] = w1;
                }
                if (j < n4) d4[j] = __ldg(s4 + j);
            } else {
                // Strictly in-bounds funnel-shifted load (never reads before s[0] or past s[len-1]!)
                if (k < smis && k + 4u <= len) {
                    for (uint32_t q = 0; q < 4u; q++) dp[k + q] = __ldg(s + k + q);
                    k += 4u;
                    d4 = (uint32_t*)(dp + k);
                    sp = s + k;
                }
                uint32_t n4_safe = 0u;
                if (k >= smis) {
                    uint32_t avail_s = len - (k - smis);
                    uint32_t n_words = avail_s >> 2;
                    if (n_words >= 2u) {
                        n4_safe = n_words - 1u;
                        const uint32_t* __restrict__ s4 = (const uint32_t*)((uintptr_t)sp & ~uintptr_t(3u));
                        uint32_t sh_bits = smis << 3;
                        uint32_t prev = __ldg(s4);
                        for (uint32_t j = 0; j < n4_safe; j++) {
                            uint32_t cur = __ldg(s4 + j + 1u);
                            d4[j] = __funnelshift_r(prev, cur, sh_bits);
                            prev = cur;
                        }
                    }
                }
                for (uint32_t j = k + (n4_safe << 2); j < len; j++) dp[j] = __ldg(s + j);
                out.len = ol + len;
                return;
            }
            for (uint32_t j = k + (n4 << 2); j < len; j++) dp[j] = __ldg(s + j);
        } else {
            for (uint32_t k = 0; k < len; k++) dp[k] = __ldg(s + k);
        }
        out.len = ol + len;
    } else {
        uint32_t avail = (ol < oc) ? (oc - ol) : 0u;
        for (uint32_t k = 0; k < avail; k++) ob[ol + k] = __ldg(s + k);
        out.len = ol + len;
        out.overflow = true;
    }
}

// Inline 1-token fast-path for pp_slice_needs_expand: handles ~80% of macro args (single non-macro ident or number) with ZERO ABI call!
__device__ __forceinline__ bool pp_slice_needs_expand_fast(
    const char* s, uint32_t len, const PpTuState& st, const uint32_t* bloom,
    const uint32_t* gbloom, PpDepLog* deps, uint32_t hmask)
{
    if (len == 0u) return false;
    if (!deps && len <= 32u) {
        unsigned char c0 = (unsigned char)s[0];
        if (is_digit_ch(c0)) {
            uint32_t q = 1u;
            while (q < len && (is_ident_cont_ch((unsigned char)s[q]) || s[q] == '.')) q++;
            if (q == len) return false;
        } else if (is_ident_start_ch(c0) && !(c0 == '_' && len >= 8u && s[1] == '_')) {
            uint64_t h = 14695981039346656037ULL;
            h ^= c0; h *= 1099511628211ULL;
            uint32_t q = 1u;
            while (q < len) {
                unsigned char ch = (unsigned char)s[q];
                if (!is_ident_cont_ch(ch)) break;
                h ^= ch; h *= 1099511628211ULL;
                q++;
            }
            if (q == len) {
                if ((gbloom && !bloom_test_ldg(gbloom, PP_GBLOOM_MASK, h)) ||
                    !bloom_test(bloom, PP_BLOOM_MASK, h) ||
                    st.hash_head[(uint32_t)(h & hmask)] == PP_HASH_EMPTY) {
                    return false;
                }
                return true;
            }
        }
    }
    return pp_slice_needs_expand_ni(s, len, bloom, gbloom, deps);
}

// Outlined cold helper: dispatch function-like macro call from ITF_SCAN!
// Split from object-like dispatch so neither path pays the other's register/spill footprint!
inline __device__ __noinline__ bool pp_iter_dispatch_func_ni(
    PpExpCtx& ctx, PpIterFrame* stk, int& sp, PpOutBuf& out,
    uint32_t& cur_line, uint32_t& i, uint32_t j, uint32_t next_sk_s,
    int32_t mid, const int32_t* eff_hs, int eff_hs_len, uint32_t alias_hs_mark, bool& pushed)
{
    const PpTuState&   st    = *ctx.st;
    const PpVfsShared& sh    = *ctx.sh;
    const uint32_t*    bloom = ctx.bloom;
    PpScratch&         scr   = *ctx.scr;
    PpIterFrame&       f     = stk[sp];
    const char*        in    = f.in;
    uint32_t           in_len = f.in_len;

    uint32_t k = j;
    while (k < in_len) {
        if (is_space_ch((unsigned char)in[k])) { k++; continue; }
        if (in[k] == '\\' && k + 1 < in_len && in[k + 1] == '\n') { k += 2; continue; }
        if (in[k] == '/' && k + 1 < in_len && in[k + 1] == '*') {
            k += 2;
            while (k + 1 < in_len && !(in[k] == '*' && in[k + 1] == '/')) k++;
            if (k + 1 < in_len) k += 2;
            continue;
        }
        if (in[k] == '/' && k + 1 < in_len && in[k + 1] == '/') {
            k += 2; while (k < in_len && in[k] != '\n') k++; continue;
        }
        break;
    }
    if (k >= in_len || in[k] != '(') {
        scr.restore(alias_hs_mark);
        return false;
    }

    uint32_t m_def_id = st.macros[mid].def_id;
    const VfsMacroDef& m = sh.defs[m_def_id];

    const VfsMacroDef* const_m = nullptr;
    int8_t paren_wrap_mode = -1;
    if (m.flags & VMD_FUNC_CONST) {
        const_m = &m;
    } else if ((m.extra_flags & VMDX_PAREN_ARG) && m.num_params == 1 && !m.is_variadic && m.paste_sfx_off == 0u) {
        paren_wrap_mode = (int8_t)m.paste_sfx_len;
    } else if (m.flags & VMD_CALL_WRAPPER) {
        pp_resolve_call_wrapper_ni(ctx, mid, m, eff_hs, eff_hs_len, const_m, paren_wrap_mode);
    }
    if (f.depth == 0) ctx.root_call_off = i;
    if (const_m) {
        int cnargs = 0;
        uint32_t alines = pp_skip_func_const_args_ni(in, in_len, k, sh.diag.d_recs ? &cnargs : nullptr);
        if (sh.diag.d_recs) {
            // Note: for 1-param non-variadic macro F(), empty parens pass 1 empty argument in C99
            int eff_cn = (cnargs == 0 && m.num_params == 1 && !m.is_variadic) ? 1 : cnargs;
            if (eff_cn < m.num_params || (!m.is_variadic && eff_cn > m.num_params)) {
                pp_emit_macro_arg_diag_ni(ctx, m, cur_line, (f.depth == 0) ? i : ctx.root_call_off,
                                          eff_cn, eff_cn < m.num_params);
            }
        }
        scr.restore(alias_hs_mark);
        out.putc(' ');
        if (const_m->body_len > 0) pp_out_puts_fast(out, sh.text + const_m->body_off, const_m->body_len);
        out.putc(' ');
        for (uint32_t nl = 0; nl < alines; nl++) out.putc('\n');
        cur_line += alines;
        i = k; return true;
    }
    k++;
    uint32_t raw_a_s = k;
    uint32_t arg_mark = scr.mark();
    uint32_t s_aoff0 = 0u, s_alen0 = 0u;
    uint32_t* arg_off = nullptr;
    uint32_t* arg_len = nullptr;
    uint32_t arg_lines = 0;
    int nargs = 0;
    int total_nargs = 0;
    bool fast_1p_done = false;
    if (m.num_params == 1 && !m.is_variadic) {
        uint32_t fk = k;
        int pd = 1;
        bool simple = true;
        while (fk < in_len && pd > 0) {
            char ac = in[fk];
            if (ac == '(') { pd++; fk++; }
            else if (ac == ')') { pd--; fk++; }
            else if (ac == '"' || ac == '\'' || ac == '/' || ac == '\\' || ac == '\n' || (ac == ',' && pd == 1)) {
                simple = false; break;
            } else fk++;
        }
        if (simple && pd == 0) {
            s_aoff0 = k;
            s_alen0 = (fk > k + 1u) ? (fk - 1u - k) : 0u;
            nargs = 1;
            total_nargs = 1;
            k = fk;
            fast_1p_done = true;
        }
    }
    if (!fast_1p_done) {
        uint32_t acap = 0;
        uint32_t need_a = (uint32_t)(m.num_params + 2);
        if (need_a < 8u) need_a = 8u;
        if (need_a > PP_MAX_PARAMS + 2u) need_a = PP_MAX_PARAMS + 2u;
        uint32_t* arg_arr = (uint32_t*)scr.alloc(need_a * 2u * sizeof(uint32_t), acap);
        int max_args = (int)(acap / (2u * sizeof(uint32_t)));
        if (max_args > (int)(PP_MAX_PARAMS + 1)) max_args = (int)(PP_MAX_PARAMS + 1);
        arg_off = arg_arr;
        arg_len = arg_arr + max_args;
        nargs = pp_collect_func_args(in, in_len, k, m, arg_off, arg_len, max_args, arg_lines, &total_nargs);
    }
    if (sh.diag.d_recs && (total_nargs < m.num_params || (!m.is_variadic && total_nargs > m.num_params))) {
        pp_emit_macro_arg_diag_ni(ctx, m, cur_line, (f.depth == 0) ? i : ctx.root_call_off,
                                  total_nargs, total_nargs < m.num_params);
    }
    uint32_t raw_a_l = (k > raw_a_s) ? (k - 1u - raw_a_s) : 0u;
    uint32_t pk_chk = k;
    while (pk_chk < in_len && is_space_ch((unsigned char)in[pk_chk])) pk_chk++;
    bool no_trail_paren = (pk_chk >= in_len || in[pk_chk] != '(');

    if ((m.extra_flags & VMDX_SIMPLE_PASTE) && nargs >= 1 && no_trail_paren && arg_lines == 0 && !ctx.deps) {
        uint32_t a0o = fast_1p_done ? s_aoff0 : arg_off[0];
        uint32_t a0l = fast_1p_done ? s_alen0 : arg_len[0];
        const char* a = in + a0o;
        uint32_t al = a0l;
        while (al > 0 && is_space_ch((unsigned char)__ldg(a))) { a++; al--; }
        while (al > 0 && is_space_ch((unsigned char)__ldg(a + al - 1))) al--;
        if (al > 0) {
            uint32_t pk = m.nr_seg_off;
            uint32_t pre_len  = pk & 0xFFu;
            uint32_t post_off = (pk >> 8) & 0xFFu;
            uint32_t tok_off  = (pk >> 16) & 0xFFu;
            bool is_pfx       = (pk >> 24) != 0u;
            const char* body  = sh.text + m.body_off;
            uint64_t ph = 14695981039346656037ULL;
            uint32_t plen = 0u;
            bool ok_tok = true;
            unsigned char fc = is_pfx ? (unsigned char)__ldg(body + tok_off) : (unsigned char)__ldg(a);
            if (is_pfx) {
                for (uint32_t q = tok_off; q < pre_len; q++) {
                    ph ^= (unsigned char)__ldg(body + q); ph *= 1099511628211ULL; plen++;
                }
                for (uint32_t q = 0; q < al; q++) {
                    unsigned char ac = (unsigned char)__ldg(a + q);
                    if ((uint32_t)(PP_CC[ac] - 1u) >= 2u) { ok_tok = false; break; }
                    ph ^= ac; ph *= 1099511628211ULL; plen++;
                }
            } else {
                for (uint32_t q = 0; q < al; q++) {
                    unsigned char ac = (unsigned char)__ldg(a + q);
                    if ((uint32_t)(PP_CC[ac] - 1u) >= 2u) { ok_tok = false; break; }
                    ph ^= ac; ph *= 1099511628211ULL; plen++;
                }
                for (uint32_t q = post_off; q < tok_off; q++) {
                    ph ^= (unsigned char)__ldg(body + q); ph *= 1099511628211ULL; plen++;
                }
            }
            if (ok_tok && !(fc == '_' && plen >= 8u) &&
                (!ctx.gbloom || !bloom_test_ldg(ctx.gbloom, PP_GBLOOM_MASK, ph))) {
                out.putc(' ');
                if (pre_len) pp_out_puts_fast(out, body, pre_len);
                pp_out_puts_fast(out, a, al);
                if (post_off < m.body_len) pp_out_puts_fast(out, body + post_off, m.body_len - post_off);
                out.putc(' ');
                scr.restore(arg_mark); scr.restore(alias_hs_mark);
                i = k; return true;
            }
        }
    }

    if ((m.flags & VMD_PASTE_SUFFIX) && nargs >= 1 && no_trail_paren && arg_lines == 0) {
        uint32_t a0o = fast_1p_done ? s_aoff0 : arg_off[0];
        uint32_t a0l = fast_1p_done ? s_alen0 : arg_len[0];
        uint32_t out_save = out.len;
        out.putc(' ');
        if (pp_try_paste_suffix_ni(m, sh, in, a0o, a0l, out)) {
            out.putc(' ');
            scr.restore(arg_mark); scr.restore(alias_hs_mark);
            i = k; return true;
        }
        out.len = out_save;
    }

    if (paren_wrap_mode >= 0 && nargs >= 1 && no_trail_paren && arg_lines == 0) {
        uint32_t a0o = fast_1p_done ? s_aoff0 : arg_off[0];
        uint32_t a0l = fast_1p_done ? s_alen0 : arg_len[0];
        const char* a = in + a0o;
        uint32_t al = a0l;
        while (al > 0 && is_space_ch((unsigned char)*a)) { a++; al--; }
        while (al > 0 && is_space_ch((unsigned char)a[al - 1])) al--;
        out.putc(' ');
        if (paren_wrap_mode) out.putc('(');
        if (al == 0 || !pp_slice_needs_expand_fast(a, al, st, bloom, ctx.gbloom, ctx.deps, st.hash_cap - 1u)) {
            if (al > 0) pp_out_puts_fast(out, a, al);
            if (paren_wrap_mode) out.putc(')');
            out.putc(' ');
            scr.restore(arg_mark); scr.restore(alias_hs_mark);
            i = k; return true;
        }
        if (sp + 1 < PP_ITER_MAX_STK) {
            f.u.scan.call_arg_mark   = arg_mark;
            f.u.scan.call_alias_mark = alias_hs_mark;
            f.u.scan.call_flags      = paren_wrap_mode ? CF_PAREN_WRAP : 0u;
            f.i = k; f.out = out; f.cur_line = cur_line; f.u.scan.next_sk_s = next_sk_s;
            PpIterFrame& cf = stk[sp + 1];
            cf.kind = ITF_SCAN; cf.pop_act = POP_PAREN_DONE; cf.depth = f.depth + 1u; cf.sub_flags = 0;
            cf.cur_line = cur_line; cf.scr_mark = 0; cf.i = 0; cf.in_len = al;
            cf.in = a; cf.out = out; cf.hs = eff_hs; cf.hs_len = (int16_t)eff_hs_len;
            cf.u.scan.skips = nullptr; cf.u.scan.num_skips = 0; cf.u.scan.sk_idx = 0; cf.u.scan.next_sk_s = UINT32_MAX;
            cf.u.scan.last_fmid = -1; cf.u.scan.last_fout_l = 0;
            sp++; pushed = true; return true;
        }
    }

    if ((m.flags & VMD_FUNC_NO_RESCAN) && sh.nr_segs && m.nr_seg_cnt > 0 &&
        no_trail_paren && arg_lines == 0 && sp + 1 < PP_ITER_MAX_STK) {
        out.putc(' ');
        f.u.scan.call_arg_mark   = arg_mark;
        f.u.scan.call_alias_mark = alias_hs_mark;
        f.i = k; f.out = out; f.cur_line = cur_line; f.u.scan.next_sk_s = next_sk_s;
        PpIterFrame& nf = stk[sp + 1];
        nf.kind = ITF_NRSEG; nf.pop_act = POP_NRSEG_DONE; nf.depth = f.depth; nf.sub_flags = 0;
        nf.cur_line = cur_line; nf.scr_mark = 0; nf.i = 0; nf.in_len = m.nr_seg_cnt;
        nf.in = sh.text + m.body_off; nf.out = out; nf.hs = eff_hs; nf.hs_len = (int16_t)eff_hs_len;
        nf.u.nrseg.nr_seg_off = m.nr_seg_off;
        nf.u.nrseg.def_id     = m_def_id;
        nf.u.nrseg.arg_buf    = in;
        nf.u.nrseg.s_aoff0    = s_aoff0;
        nf.u.nrseg.s_alen0    = s_alen0;
        nf.u.nrseg.arg_off    = fast_1p_done ? &nf.u.nrseg.s_aoff0 : arg_off;
        nf.u.nrseg.arg_len    = fast_1p_done ? &nf.u.nrseg.s_alen0 : arg_len;
        nf.u.nrseg.nargs      = (int16_t)nargs;
        for (int q = 0; q < 6; q++) nf.u.nrseg.p_st[q] = 0;
        sp++; pushed = true; return true;
    }

    if (!out.overflow && no_trail_paren && arg_lines == 0 &&
        mid == f.u.scan.last_fmid && cur_line == f.u.scan.last_fline &&
        raw_a_l == f.u.scan.last_farg_l && f.u.scan.last_fout_l > 0 &&
        dev_streq(in + raw_a_s, raw_a_l, in + f.u.scan.last_farg_s, raw_a_l)) {
        scr.restore(arg_mark); scr.restore(alias_hs_mark);
        out.putc(' '); pp_out_puts_fast(out, out.buf + f.u.scan.last_fout_s, f.u.scan.last_fout_l); out.putc(' ');
        i = k; return true;
    }

    bool tiny_cc = ((m.num_params == 1 && !m.is_variadic && raw_a_l <= 16u) ||
                    (m.num_params <= 4 && !m.is_variadic && raw_a_l <= 32u && m.body_len >= 12u));
    bool use_cc = (!out.overflow && no_trail_paren && arg_lines == 0 &&
                   raw_a_l <= 256u && m.num_params <= 6 && ctx.ccache != nullptr &&
                   !(m.flags & (VMD_FUNC_NO_RESCAN | VMD_PASTE_SUFFIX)) &&
                   (m.body_len >= 48u || tiny_cc));
    uint64_t cc_h1 = 0, cc_h2 = 0;
    uint32_t cc_slot = 0, cc_len = 0;
    const char* cc_ptr = nullptr;
    if (use_cc && pp_ccache_lookup(ctx.ccache, ctx.cc_text, ctx.root_out_buf, m_def_id, in + raw_a_s, raw_a_l, eff_hs, eff_hs_len, cc_h1, cc_h2, cc_slot, cc_ptr, cc_len)) {
        scr.restore(arg_mark); scr.restore(alias_hs_mark);
        out.putc(' '); pp_out_puts_fast(out, cc_ptr, cc_len); out.putc(' ');
        i = k; return true;
    }

    uint32_t c_pre_mask = 0u;
    if (f.u.scan.skips && f.u.scan.sk_idx < f.u.scan.num_skips && !(m.flags & VMD_FUNC_NO_RESCAN)) {
        uint32_t tmp_o = s_aoff0, tmp_l = s_alen0;
        c_pre_mask = pp_check_pre_exp_mask_ni(in, f.u.scan.skips, f.u.scan.sk_idx, f.u.scan.num_skips,
                                              fast_1p_done ? &tmp_o : arg_off,
                                              fast_1p_done ? &tmp_l : arg_len, nargs);
    }

    f.u.scan.call_mid        = mid;
    f.u.scan.call_def_id     = m_def_id;
    f.u.scan.call_out_mark   = out.len;
    out.putc(' ');
    f.u.scan.call_body_s     = out.len;
    f.u.scan.call_arg_mark   = arg_mark;
    f.u.scan.call_alias_mark = alias_hs_mark;
    f.u.scan.call_raw_as     = raw_a_s;
    f.u.scan.call_raw_al     = raw_a_l;
    f.u.scan.call_arg_lines  = (uint16_t)arg_lines;
    f.u.scan.call_eff_hs     = eff_hs;
    f.u.scan.call_eff_hs_len = (int16_t)eff_hs_len;
    f.u.scan.call_prev_mhs   = (int16_t)ctx.min_hs_hit;
    f.u.scan.call_cc_h1      = cc_h1;
    f.u.scan.call_cc_h2      = cc_h2;
    f.u.scan.call_cc_slot    = (uint8_t)cc_slot;
    f.u.scan.call_flags      = (no_trail_paren ? CF_NO_TRAIL : 0u) |
                               (use_cc ? CF_USE_CC : 0u) |
                               (tiny_cc ? CF_TINY_CC : 0u) |
                               (ctx.used_dynamic_builtin ? CF_PREV_DYN : 0u);
    f.u.scan.trail_cnt       = 0u;
    if (use_cc) {
        for (int q = 0; q < 4; q++) { f.u.scan.call_prev_eb[q] = ctx.call_exp_bloom[q]; ctx.call_exp_bloom[q] = 0ULL; }
        pp_exp_bloom_set(ctx.call_exp_bloom, mid);
    }
    ctx.used_dynamic_builtin = false;
    ctx.min_hs_hit = 9999;
    f.i = k; f.out = out; f.cur_line = cur_line; f.u.scan.next_sk_s = next_sk_s;
    if (m.body_len > 0 &&
        pp_iter_start_macro_body_ni(ctx, stk, sp, POP_FUNC_DONE, cur_line, mid,
                                    in, arg_off, arg_len, nargs, s_aoff0, s_alen0, fast_1p_done,
                                    f.out, eff_hs, eff_hs_len, f.depth, c_pre_mask)) {
        sp++;
        pushed = true;
        return true;
    }
    out = f.out;
    bool call_dyn = ctx.used_dynamic_builtin;
    int  call_mhs = ctx.min_hs_hit;
    ctx.used_dynamic_builtin = ((f.u.scan.call_flags & CF_PREV_DYN) != 0) || call_dyn;
    ctx.min_hs_hit = (f.u.scan.call_prev_mhs < call_mhs) ? f.u.scan.call_prev_mhs : call_mhs;
    if (use_cc) { for (int q = 0; q < 4; q++) ctx.call_exp_bloom[q] |= f.u.scan.call_prev_eb[q]; }
    scr.restore(arg_mark);
    if (!no_trail_paren && out.len > f.u.scan.call_out_mark) {
        f.out = out;
        if (pp_iter_try_trail_hop_ni(ctx, stk, sp)) { sp++; pushed = true; return true; }
        out = f.out;
    }
    scr.restore(alias_hs_mark);
    out.putc(' ');
    for (uint32_t nl = 0; nl < f.u.scan.call_arg_lines; nl++) out.putc('\n');
    cur_line += f.u.scan.call_arg_lines;
    i = f.i; return true;
}

// Outlined lean helper: dispatch non-trivial object-like macro call from ITF_SCAN!
inline __device__ __noinline__ bool pp_iter_dispatch_obj_ni(
    PpExpCtx& ctx, PpIterFrame* stk, int& sp, PpOutBuf& out,
    uint32_t& cur_line, uint32_t& i, uint32_t j, uint32_t next_sk_s,
    int32_t mid, bool& pushed)
{
    const PpTuState&   st    = *ctx.st;
    const PpVfsShared& sh    = *ctx.sh;
    PpScratch&         scr   = *ctx.scr;
    PpIterFrame&       f     = stk[sp];
    const char*        in    = f.in;
    uint32_t           in_len = f.in_len;

    const VfsMacroDef& m0 = sh.defs[st.macros[mid].def_id];
    const int32_t* eff_hs = f.hs;
    int eff_hs_len = f.hs_len;
    uint32_t alias_hs_mark = scr.mark();
    if (m0.extra_flags & VMDX_SINGLE_IDENT) {
        uint32_t hcap = 0;
        int32_t* hop_hs = (int32_t*)scr.alloc(PP_MAX_HIDESET * sizeof(int32_t), hcap);
        if (hcap >= PP_MAX_HIDESET * sizeof(int32_t)) {
            for (int h_i = 0; h_i < f.hs_len && h_i < PP_MAX_HIDESET; h_i++) hop_hs[h_i] = f.hs[h_i];
            eff_hs = hop_hs;
            pp_follow_obj_alias<false>(ctx, in, in_len, j, mid, hop_hs, eff_hs_len);
        }
    }
    uint32_t m_def_id = st.macros[mid].def_id;
    const VfsMacroDef& m = sh.defs[m_def_id];
    if (m.num_params >= 0) {
        return pp_iter_dispatch_func_ni(ctx, stk, sp, out, cur_line, i, j, next_sk_s, mid, eff_hs, eff_hs_len, alias_hs_mark, pushed);
    }

    if (m.flags & VMD_EMPTY) { scr.restore(alias_hs_mark); out.putc(' '); i = j; return true; }
    if (m.flags & VMD_SIMPLE_LIT) {
        scr.restore(alias_hs_mark);
        out.putc(' '); pp_out_puts_fast(out, sh.text + m.body_off, m.body_len); out.putc(' ');
        i = j; return true;
    }
    uint32_t pk_chk = j;
    while (pk_chk < in_len && is_space_ch((unsigned char)in[pk_chk])) pk_chk++;
    bool no_trail_paren = (pk_chk >= in_len || in[pk_chk] != '(');
    if (!out.overflow && no_trail_paren &&
        mid == f.u.scan.last_fmid && cur_line == f.u.scan.last_fline &&
        f.u.scan.last_farg_l == UINT32_MAX && f.u.scan.last_fout_l > 0) {
        scr.restore(alias_hs_mark);
        out.putc(' '); pp_out_puts_fast(out, out.buf + f.u.scan.last_fout_s, f.u.scan.last_fout_l); out.putc(' ');
        i = j; return true;
    }
    bool use_cc = (!out.overflow && no_trail_paren && ctx.ccache != nullptr && m.body_len >= 12u);
    uint64_t cc_h1 = 0, cc_h2 = 0;
    uint32_t cc_slot = 0, cc_len = 0;
    const char* cc_ptr = nullptr;
    if (use_cc && pp_ccache_lookup(ctx.ccache, ctx.cc_text, ctx.root_out_buf, m_def_id, nullptr, UINT32_MAX, eff_hs, eff_hs_len, cc_h1, cc_h2, cc_slot, cc_ptr, cc_len)) {
        scr.restore(alias_hs_mark);
        out.putc(' '); pp_out_puts_fast(out, cc_ptr, cc_len); out.putc(' ');
        i = j; return true;
    }

    f.u.scan.call_mid        = mid;
    f.u.scan.call_def_id     = m_def_id;
    f.u.scan.call_out_mark   = out.len;
    out.putc(' ');
    f.u.scan.call_body_s     = out.len;
    f.u.scan.call_alias_mark = alias_hs_mark;
    f.u.scan.call_arg_mark   = alias_hs_mark;
    f.u.scan.call_arg_lines  = 0u;
    f.u.scan.call_eff_hs     = eff_hs;
    f.u.scan.call_eff_hs_len = (int16_t)eff_hs_len;
    f.u.scan.call_prev_mhs   = (int16_t)ctx.min_hs_hit;
    f.u.scan.call_cc_h1      = cc_h1;
    f.u.scan.call_cc_h2      = cc_h2;
    f.u.scan.call_cc_slot    = (uint8_t)cc_slot;
    f.u.scan.call_flags      = (no_trail_paren ? CF_NO_TRAIL : 0u) |
                               (use_cc ? CF_USE_CC : 0u) |
                               (ctx.used_dynamic_builtin ? CF_PREV_DYN : 0u);
    f.u.scan.trail_cnt       = 0u;
    if (use_cc) {
        for (int q = 0; q < 4; q++) { f.u.scan.call_prev_eb[q] = ctx.call_exp_bloom[q]; ctx.call_exp_bloom[q] = 0ULL; }
        pp_exp_bloom_set(ctx.call_exp_bloom, mid);
    }
    ctx.used_dynamic_builtin = false;
    ctx.min_hs_hit = 9999;
    f.i = j; f.out = out; f.cur_line = cur_line; f.u.scan.next_sk_s = next_sk_s;
    if (pp_iter_start_macro_body_ni(ctx, stk, sp, POP_OBJ_DONE, cur_line, mid,
                                    nullptr, nullptr, nullptr, 0, 0u, 0u, false,
                                    f.out, eff_hs, eff_hs_len, f.depth, 0u)) {
        sp++;
        pushed = true;
        return true;
    }
    out = f.out;
    bool call_dyn = ctx.used_dynamic_builtin;
    int  call_mhs = ctx.min_hs_hit;
    ctx.used_dynamic_builtin = ((f.u.scan.call_flags & CF_PREV_DYN) != 0) || call_dyn;
    ctx.min_hs_hit = (f.u.scan.call_prev_mhs < call_mhs) ? f.u.scan.call_prev_mhs : call_mhs;
    if (use_cc) { for (int q = 0; q < 4; q++) ctx.call_exp_bloom[q] |= f.u.scan.call_prev_eb[q]; }
    scr.restore(alias_hs_mark);
    out.putc(' ');
    i = j; return true;
}

// Outlined cold helper: handle POP_OBJ_DONE / POP_FUNC_DONE / POP_TRAIL_DONE
inline __device__ __noinline__ void pp_iter_pop_call_ni(PpExpCtx& ctx, PpIterFrame* stk, int& sp, uint8_t pact) {
    PpScratch& scr = *ctx.scr;
    PpIterFrame& p = stk[sp];
    if (pact == POP_OBJ_DONE || pact == POP_FUNC_DONE) {
        bool is_func = (pact == POP_FUNC_DONE);
        bool call_dyn = ctx.used_dynamic_builtin;
        int  call_mhs = ctx.min_hs_hit;
        uint8_t cf = p.u.scan.call_flags;
        bool no_trail = (cf & CF_NO_TRAIL) != 0;
        bool use_cc   = (cf & CF_USE_CC) != 0;
        ctx.used_dynamic_builtin = ((cf & CF_PREV_DYN) != 0) || call_dyn;
        ctx.min_hs_hit = (p.u.scan.call_prev_mhs < call_mhs) ? p.u.scan.call_prev_mhs : call_mhs;
        if (!call_dyn && !p.out.overflow && p.out.len <= p.out.cap && no_trail && p.u.scan.call_arg_lines == 0) {
            uint32_t out_l = p.out.len - p.u.scan.call_body_s;
            uint32_t min_l = is_func ? 8u : 32u;
            if (out_l >= min_l) {
                p.u.scan.last_fmid   = p.u.scan.call_mid;
                p.u.scan.last_farg_s = is_func ? p.u.scan.call_raw_as : 0u;
                p.u.scan.last_farg_l = is_func ? p.u.scan.call_raw_al : UINT32_MAX;
                p.u.scan.last_fout_s = p.u.scan.call_body_s;
                p.u.scan.last_fout_l = out_l;
                p.u.scan.last_fline  = p.cur_line;
            }
            uint32_t cc_min = is_func ? ((cf & CF_TINY_CC) ? 5u : 32u) : 16u;
            if (use_cc && call_mhs >= p.u.scan.call_eff_hs_len && out_l >= cc_min) {
                pp_ccache_store(ctx.ccache, ctx.cc_text, ctx.root_out_buf,
                                p.u.scan.call_cc_slot, p.u.scan.call_cc_h1, p.u.scan.call_cc_h2,
                                ctx.call_exp_bloom, p.u.scan.call_def_id,
                                is_func ? p.u.scan.call_raw_al : UINT32_MAX,
                                p.out.buf, p.u.scan.call_body_s, out_l);
            }
        }
        if (use_cc) {
            for (int q = 0; q < 4; q++) ctx.call_exp_bloom[q] |= p.u.scan.call_prev_eb[q];
        }
        if (is_func) scr.restore(p.u.scan.call_arg_mark);
        if (!no_trail && p.out.len > p.u.scan.call_out_mark) {
            if (pp_iter_try_trail_hop_ni(ctx, stk, sp)) { sp++; return; }
        }
        scr.restore(p.u.scan.call_alias_mark);
        p.out.putc(' ');
        if (p.u.scan.call_arg_lines > 0) {
            for (uint32_t nl = 0; nl < p.u.scan.call_arg_lines; nl++) p.out.putc('\n');
            p.cur_line += p.u.scan.call_arg_lines;
        }
    } else if (pact == POP_TRAIL_DONE) {
        scr.restore(p.u.scan.call_arg_mark);
        if (pp_iter_try_trail_hop_ni(ctx, stk, sp)) { sp++; return; }
        scr.restore(p.u.scan.call_alias_mark);
        p.out.putc(' ');
        if (p.u.scan.call_arg_lines > 0) {
            for (uint32_t nl = 0; nl < p.u.scan.call_arg_lines; nl++) p.out.putc('\n');
            p.cur_line += p.u.scan.call_arg_lines;
        }
    }
}

// 100% Non-Recursive Explicit-Stack Iterative Macro Expander (L1-resident stack, ~0 hot spills!)
__device__ __forceinline__ void pp_expand_iter(
    PpExpCtx& ctx, uint32_t line_no,
    const char* root_in, uint32_t root_in_len,
    PpOutBuf& root_out, PpIterFrame* stk)
{
    const PpTuState&   st    = *ctx.st;
    const PpVfsShared& sh    = *ctx.sh;
    const uint32_t*    bloom = ctx.bloom;
    PpScratch&         scr   = *ctx.scr;
    uint32_t           epoch = ctx.epoch;
    uint32_t           hmask = st.hash_cap - 1u;

    int sp = 0;
    {
        PpIterFrame& f0 = stk[0];
        f0.kind = ITF_SCAN; f0.pop_act = POP_ROOT; f0.depth = 0; f0.sub_flags = 0;
        f0.cur_line = line_no; f0.scr_mark = 0; f0.i = 0; f0.in_len = root_in_len;
        f0.in = root_in; f0.out = root_out; f0.hs = nullptr; f0.hs_len = 0;
        f0.u.scan.skips = nullptr; f0.u.scan.num_skips = 0; f0.u.scan.sk_idx = 0; f0.u.scan.next_sk_s = UINT32_MAX;
        f0.u.scan.last_fmid = -1; f0.u.scan.last_fout_l = 0;
    }

    while (sp >= 0) {
        PpIterFrame& f = stk[sp];

        if (f.kind == ITF_SCAN) {
            PpOutBuf out = f.out;
            uint32_t cur_line = f.cur_line;
            if (f.depth > 20u) {
                pp_out_puts_fast(out, f.in + f.i, f.in_len - f.i);
                f.i = f.in_len;
            }
            const char* __restrict__ in = f.in;
            uint32_t in_len = f.in_len;
            uint32_t i = f.i;
            uint32_t next_sk_s = f.u.scan.next_sk_s;
            bool pushed = false;

            while (i < in_len) {
                if (i >= next_sk_s) {
                    if (i == next_sk_s) {
                        uint32_t se = f.u.scan.skips[f.u.scan.sk_idx].e;
                        if (se > in_len) se = in_len;
                        pp_out_puts_fast(out, in + i, se - i);
                        i = se;
                        f.u.scan.sk_idx++;
                        next_sk_s = (f.u.scan.sk_idx < f.u.scan.num_skips) ? f.u.scan.skips[f.u.scan.sk_idx].s : UINT32_MAX;
                        continue;
                    }
                    while (f.u.scan.sk_idx < f.u.scan.num_skips && f.u.scan.skips[f.u.scan.sk_idx].s < i) f.u.scan.sk_idx++;
                    next_sk_s = (f.u.scan.sk_idx < f.u.scan.num_skips) ? f.u.scan.skips[f.u.scan.sk_idx].s : UINT32_MAX;
                }

                unsigned char c = (unsigned char)__ldg(in + i);
                uint8_t cc = PP_CC[c];
                if (cc == 0) {
                    uint32_t lim0 = (next_sk_s < in_len) ? next_sk_s : in_len;
                    char* __restrict__ ob = out.buf;
                    uint32_t oc = out.cap;
                    uint32_t ol = out.len;
                    if (ol + (lim0 - i) <= oc) {
                        ob[ol++] = (char)c;
                        i++;
                        while (i + 1u < lim0) {
                            unsigned char ch0 = (unsigned char)__ldg(in + i);
                            unsigned char ch1 = (unsigned char)__ldg(in + i + 1u);
                            if (PP_CC[ch0] != 0) break;
                            ob[ol++] = (char)ch0; i++;
                            if (PP_CC[ch1] != 0) break;
                            ob[ol++] = (char)ch1; i++;
                        }
                        if (i < lim0) {
                            unsigned char ch = (unsigned char)__ldg(in + i);
                            if (PP_CC[ch] == 0) { ob[ol++] = (char)ch; i++; }
                        }
                    } else {
                        if (ol < oc) ob[ol] = (char)c; else out.overflow = true;
                        ol++; i++;
                        while (i < lim0) {
                            unsigned char ch = (unsigned char)__ldg(in + i);
                            if (PP_CC[ch] != 0) break;
                            if (ol < oc) ob[ol] = (char)ch; else out.overflow = true;
                            ol++; i++;
                        }
                    }
                    out.len = ol;
                    continue;
                }
                if (cc == 1) {
                    uint64_t ih = 14695981039346656037ULL;
                    ih ^= c; ih *= 1099511628211ULL;
                    char* __restrict__ ob = out.buf;
                    uint32_t oc = out.cap;
                    uint32_t ol = out.len;
                    uint32_t j = i + 1;
                    if (ol + 64u <= oc) {
                        ob[ol++] = (char)c;
                        while (j < in_len) {
                            unsigned char ch = (unsigned char)__ldg(in + j);
                            if ((uint32_t)(PP_CC[ch] - 1u) >= 2u) break;
                            ih ^= ch; ih *= 1099511628211ULL;
                            if (ol < oc) ob[ol] = (char)ch;
                            ol++; j++;
                        }
                    } else {
                        if (ol < oc) ob[ol] = (char)c;
                        ol++;
                        while (j < in_len) {
                            unsigned char ch = (unsigned char)__ldg(in + j);
                            if ((uint32_t)(PP_CC[ch] - 1u) >= 2u) break;
                            ih ^= ch; ih *= 1099511628211ULL;
                            if (ol < oc) ob[ol] = (char)ch;
                            ol++; j++;
                        }
                    }
                    uint32_t ilen = j - i;
                    const char* id = in + i;
                    uint32_t spliced_lines = 0u;
                    if (j < in_len && __ldg(in + j) == '\\' && pp_line_splice_len(in, j, in_len) > 0u) {
                        uint32_t out_id_start = out.len;
                        while (j < in_len) {
                            uint32_t spl = pp_line_splice_len(in, j, in_len);
                            if (spl) { j += spl; spliced_lines++; continue; }
                            unsigned char ch = (unsigned char)__ldg(in + j);
                            if ((uint32_t)(PP_CC[ch] - 1u) >= 2u) break;
                            ih ^= ch; ih *= 1099511628211ULL;
                            if (ol < oc) ob[ol] = (char)ch;
                            ol++; j++;
                        }
                        if (ol <= oc) {
                            id = ob + out_id_start;
                            ilen = ol - out_id_start;
                        }
                    }
                    cur_line += spliced_lines;
                    if (j < in_len && pp_is_lit_prefix_for_quote(id, ilen, __ldg(in + j))) {
                        if (ol > oc) out.overflow = true;
                        out.len = ol;
                        char q = __ldg(in + j);
                        out.putc(q); j++;
                        while (j < in_len && __ldg(in + j) != q) {
                            uint32_t qspl = pp_line_splice_len(in, j, in_len);
                            if (qspl) { cur_line++; j += qspl; continue; }
                            char qc = __ldg(in + j);
                            if (qc == '\\' && j + 1 < in_len) {
                                out.putc(qc); j++;
                                out.putc(__ldg(in + j)); j++;
                            } else {
                                if (qc == '\n') cur_line++;
                                out.putc(qc); j++;
                            }
                        }
                        if (j < in_len) { out.putc(__ldg(in + j)); j++; }
                        i = j; continue;
                    }

                    if (c == '_' && ilen >= 8 && id[1] == '_') {
                        if (pp_emit_special_builtin_ni(ctx, cur_line, id, ilen, i, out)) {
                            i = j; continue;
                        }
                    }

                    bool in_gb = (!ctx.gbloom || bloom_test_ldg(ctx.gbloom, PP_GBLOOM_MASK, ih));
                    int32_t mid = -1;
                    if (in_gb && bloom_test_ldg(bloom, PP_BLOOM_MASK, ih)) {
                        // Inline 1-hop head check (eliminates ABI call + register spills on 95%+ of macro hits & Bloom FPs!)
                        uint16_t cur = __ldg(st.hash_head + (uint32_t)(ih & hmask));
                        if (cur != PP_HASH_EMPTY) {
                            uint4 raw = __ldg((const uint4*)(st.macros + cur));
                            uint16_t tag = (uint16_t)(ih >> 32);
                            if ((uint16_t)(raw.w >> 16) == tag && raw.y <= epoch && epoch < raw.z) {
                                const VfsMacroDef& hd = sh.defs[raw.x];
                                if (hd.name_hash == ih && hd.name_len == ilen && pp_streq_fast(sh.text + hd.name_off, id, ilen)) {
                                    mid = (int32_t)cur;
                                } else if ((uint16_t)(raw.w & 0xFFFFu) != PP_HASH_EMPTY) {
                                    mid = pp_find_macro_epoch(st, sh, id, ilen, ih, epoch);
                                }
                            } else if ((uint16_t)(raw.w & 0xFFFFu) != PP_HASH_EMPTY) {
                                mid = pp_find_macro_epoch(st, sh, id, ilen, ih, epoch);
                            }
                        }
                    }
                    if (ctx.deps) {
                        if (mid >= 0) ctx.deps->record(ih, st.macros[mid].def_id);
                        else if (ctx.gbloom && in_gb) ctx.deps->record(ih, UINT32_MAX);
                    }
                    if (mid >= 0) {
                        int hidx = hideset_index(f.hs, f.hs_len, mid);
                        if (hidx >= 0) {
                            if (hidx < ctx.min_hs_hit) ctx.min_hs_hit = hidx;
                        } else {
                            if (ctx.ccache) pp_exp_bloom_set(ctx.call_exp_bloom, mid);
                            const VfsMacroDef& m0 = sh.defs[st.macros[mid].def_id];
                            if (m0.num_params < 0 && (m0.flags & (VMD_EMPTY | VMD_SIMPLE_LIT))) {
                                out.putc(' ');
                                if (m0.flags & VMD_SIMPLE_LIT) {
                                    pp_out_puts_fast(out, sh.text + m0.body_off, m0.body_len);
                                    out.putc(' ');
                                }
                                i = j; continue;
                            }
                            if (m0.num_params < 0) {
                                if (pp_iter_dispatch_obj_ni(ctx, stk, sp, out, cur_line, i, j, next_sk_s, mid, pushed)) {
                                    if (pushed) break;
                                    continue;
                                }
                            } else {
                                if (pp_iter_dispatch_func_ni(ctx, stk, sp, out, cur_line, i, j, next_sk_s, mid, f.hs, f.hs_len, scr.mark(), pushed)) {
                                    if (pushed) break;
                                    continue;
                                }
                            }
                        }
                    }
                    if (ol > oc) out.overflow = true;
                    out.len = ol;
                    i = j; continue;
                }
                if (cc == 2) {
                    char* ob = out.buf;
                    uint32_t oc = out.cap;
                    uint32_t ol = out.len;
                    if (ol < oc) ob[ol] = (char)c; else out.overflow = true;
                    ol++;
                    uint32_t j = i + 1;
                    bool hex = (c == '0' && j < in_len && (in[j] == 'x' || in[j] == 'X'));
                    while (j < in_len) {
                        unsigned char nc = (unsigned char)in[j];
                        if (nc == '\'' && j + 1 < in_len && is_ident_cont_ch((unsigned char)in[j + 1])) {
                            if (ol < oc) ob[ol] = '\''; else out.overflow = true;
                            ol++; j++;
                            if (ol < oc) ob[ol] = in[j]; else out.overflow = true;
                            ol++; j++;
                            continue;
                        }
                        if (is_ident_cont_ch(nc) || nc == '.') {
                            if (ol < oc) ob[ol] = (char)nc; else out.overflow = true;
                            ol++; j++;
                            if ((!hex && (nc == 'e' || nc == 'E')) || (hex && (nc == 'p' || nc == 'P'))) {
                                if (j < in_len && (in[j] == '+' || in[j] == '-')) {
                                    if (ol < oc) ob[ol] = in[j]; else out.overflow = true;
                                    ol++; j++;
                                }
                            }
                        } else break;
                    }
                    out.len = ol;
                    i = j; continue;
                }
                if (c == '\n') { cur_line++; out.putc('\n'); i++; continue; }
                if (c == '\0') { i++; continue; }
                uint32_t spl = pp_line_splice_len(in, i, in_len);
                if (spl) { cur_line++; i += spl; continue; }
                if (c == '/' && i + 1 < in_len && in[i + 1] == '/') {
                    i += 2; while (i < in_len && in[i] != '\n') i++;
                    out.putc(' '); continue;
                }
                if (c == '/' && i + 1 < in_len && in[i + 1] == '*') {
                    uint32_t c_start_i = i;
                    uint32_t c_start_line = cur_line;
                    if (!pp_skip_block_comment_ni(in, in_len, i, cur_line, out) && f.depth == 0) {
                        pp_emit_unterminated_bcom_diag_ni(ctx, c_start_line, c_start_i);
                    }
                    continue;
                }
                if (c == '"' || (c == '\'' && !pp_is_digit_sep_quote(in, i, 0u))) {
                    char q = (char)c;
                    out.putc(q); i++;
                    while (i < in_len && in[i] != q) {
                        uint32_t qspl = pp_line_splice_len(in, i, in_len);
                        if (qspl) { cur_line++; i += qspl; continue; }
                        if (in[i] == '\\' && i + 1 < in_len) {
                            out.putc(in[i++]); out.putc(in[i++]);
                        } else {
                            if (in[i] == '\n') cur_line++;
                            out.putc(in[i++]);
                        }
                    }
                    if (i < in_len) out.putc(in[i++]);
                    continue;
                }
                out.putc((char)c);
                i++;
            }
            if (pushed) continue;
            f.i = i; f.out = out; f.cur_line = cur_line; f.u.scan.next_sk_s = next_sk_s;
            if (f.sub_flags & 4u) scr.restore(f.scr_mark);

        } else if (f.kind == ITF_NRSEG) {
            PpOutBuf out = f.out;
            const char* __restrict__ body = f.in;
            const VfsNrSeg* segs = sh.nr_segs + f.u.nrseg.nr_seg_off;
            uint32_t nseg = f.in_len;
            uint32_t s = f.i;
            bool pushed = false;
            while (s < nseg) {
                VfsNrSeg sg = segs[s++];
                if (sg.lit_len) {
                    if (s > 1u && out.len > 0 && out.len <= out.cap &&
                        pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], (unsigned char)body[sg.lit_off])) {
                        out.putc(' ');
                    }
                    pp_out_puts_fast(out, body + sg.lit_off, sg.lit_len);
                }
                int pidx = sg.param_idx;
                if (pidx >= 0 && pidx < f.u.nrseg.nargs) {
                    if (pidx < 6 && f.u.nrseg.p_st[pidx] == 1) {
                        if (f.u.nrseg.p_len[pidx]) {
                            const char* ap = f.u.nrseg.arg_buf + f.u.nrseg.p_off[pidx];
                            if (out.len > 0 && out.len <= out.cap &&
                                pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], (unsigned char)ap[0])) {
                                out.putc(' ');
                            }
                            pp_out_puts_fast(out, ap, f.u.nrseg.p_len[pidx]);
                        }
                    } else if (pidx < 6 && f.u.nrseg.p_st[pidx] == 2) {
                        if (f.u.nrseg.p_len[pidx] && out.len > 0 && out.len <= out.cap &&
                            pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], (unsigned char)out.buf[f.u.nrseg.p_off[pidx]])) {
                            out.putc(' ');
                        }
                        pp_out_puts_fast(out, out.buf + f.u.nrseg.p_off[pidx], f.u.nrseg.p_len[pidx]);
                    } else {
                        uint32_t aoff = f.u.nrseg.arg_off[pidx];
                        uint32_t al   = f.u.nrseg.arg_len[pidx];
                        const char* a = f.u.nrseg.arg_buf + aoff;
                        while (al > 0 && is_space_ch((unsigned char)*a)) { a++; aoff++; al--; }
                        while (al > 0 && is_space_ch((unsigned char)a[al - 1])) al--;
                        if (al == 0) {
                            if (pidx < 6) { f.u.nrseg.p_off[pidx] = aoff; f.u.nrseg.p_len[pidx] = 0; f.u.nrseg.p_st[pidx] = 1; }
                        } else if (!pp_slice_needs_expand_fast(a, al, st, bloom, ctx.gbloom, ctx.deps, hmask)) {
                            if (out.len > 0 && out.len <= out.cap &&
                                pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], (unsigned char)a[0])) {
                                out.putc(' ');
                            }
                            pp_out_puts_fast(out, a, al);
                            if (pidx < 6) { f.u.nrseg.p_off[pidx] = aoff; f.u.nrseg.p_len[pidx] = al; f.u.nrseg.p_st[pidx] = 1; }
                        } else if (sp + 1 < PP_ITER_MAX_STK) {
                            if (out.len > 0 && out.len <= out.cap) {
                                unsigned char prev_c = (unsigned char)out.buf[out.len - 1];
                                if (!is_space_ch(prev_c) && prev_c != '(' && prev_c != ',' && prev_c != ';') out.putc(' ');
                            }
                            f.i = s; f.out = out;
                            f.u.nrseg.cur_pidx = (uint8_t)pidx;
                            f.u.nrseg.arg_s0   = out.len;
                            PpIterFrame& cf = stk[sp + 1];
                            cf.kind = ITF_SCAN; cf.pop_act = POP_NRSEG_ARG; cf.depth = f.depth + 1u; cf.sub_flags = 0;
                            cf.cur_line = f.cur_line; cf.scr_mark = 0; cf.i = 0; cf.in_len = al;
                            cf.in = a; cf.out = out; cf.hs = f.hs; cf.hs_len = f.hs_len;
                            cf.u.scan.skips = nullptr; cf.u.scan.num_skips = 0; cf.u.scan.sk_idx = 0; cf.u.scan.next_sk_s = UINT32_MAX;
                            cf.u.scan.last_fmid = -1; cf.u.scan.last_fout_l = 0;
                            sp++; pushed = true; break;
                        }
                    }
                }
            }
            if (pushed) continue;
            f.i = s; f.out = out;

        } else {
            PpOutBuf out = f.out;
            const VfsMacroDef& m = sh.defs[f.u.subst.def_id];
            const char* __restrict__ body = f.in;
            uint32_t blen = f.in_len;
            uint32_t i = f.i;
            bool has_hash = (f.sub_flags & 1u) != 0u;
            bool prev_was_paste = (f.sub_flags & 2u) != 0u;
            uint64_t p_fchar_mask = f.u.subst.p_fchar_mask;
            bool pushed = false;

            while (i < blen) {
                unsigned char c = (unsigned char)__ldg(body + i);
                if (!has_hash) {
                    if (PP_CC[c] == 0) {
                        char* __restrict__ ob = out.buf; uint32_t oc = out.cap; uint32_t ol = out.len;
                        if (ol + (blen - i) <= oc) {
                            ob[ol++] = (char)c; i++;
                            while (i + 1u < blen) {
                                unsigned char ch0 = (unsigned char)__ldg(body + i);
                                unsigned char ch1 = (unsigned char)__ldg(body + i + 1u);
                                if (PP_CC[ch0] != 0) break;
                                ob[ol++] = (char)ch0; i++;
                                if (PP_CC[ch1] != 0) break;
                                ob[ol++] = (char)ch1; i++;
                            }
                            if (i < blen) {
                                unsigned char ch = (unsigned char)__ldg(body + i);
                                if (PP_CC[ch] == 0) { ob[ol++] = (char)ch; i++; }
                            }
                        } else {
                            if (ol < oc) ob[ol] = (char)c; else out.overflow = true;
                            ol++; i++;
                            while (i < blen) {
                                unsigned char ch = (unsigned char)__ldg(body + i);
                                if (PP_CC[ch] != 0) break;
                                if (ol < oc) ob[ol] = (char)ch; else out.overflow = true;
                                ol++; i++;
                            }
                        }
                        out.len = ol;
                        continue;
                    }
                } else {
                    if (PP_CC_SUB[c] == 0) {
                        if ((f.sub_flags & 8u) && out.len > 0 && out.len <= out.cap &&
                            pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], c)) {
                            out.putc(' ');
                        }
                        prev_was_paste = false;
                        f.sub_flags &= ~8u;
                        char* __restrict__ ob = out.buf; uint32_t oc = out.cap; uint32_t ol = out.len;
                        if (ol + (blen - i) <= oc) {
                            ob[ol++] = (char)c; i++;
                            while (i + 1u < blen) {
                                unsigned char ch0 = (unsigned char)__ldg(body + i);
                                unsigned char ch1 = (unsigned char)__ldg(body + i + 1u);
                                if (PP_CC_SUB[ch0] != 0) break;
                                ob[ol++] = (char)ch0; i++;
                                if (PP_CC_SUB[ch1] != 0) break;
                                ob[ol++] = (char)ch1; i++;
                            }
                            if (i < blen) {
                                unsigned char ch = (unsigned char)__ldg(body + i);
                                if (PP_CC_SUB[ch] == 0) { ob[ol++] = (char)ch; i++; }
                            }
                        } else {
                            if (ol < oc) ob[ol] = (char)c; else out.overflow = true;
                            ol++; i++;
                            while (i < blen) {
                                unsigned char ch = (unsigned char)__ldg(body + i);
                                if (PP_CC_SUB[ch] != 0) break;
                                if (ol < oc) ob[ol] = (char)ch; else out.overflow = true;
                                ol++; i++;
                            }
                        }
                        out.len = ol;
                        continue;
                    }
                }
                if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
                    uint32_t q = i + 1;
                    while (q < blen && is_space_ch((unsigned char)body[q])) q++;
                    bool np = has_hash && (q + 1 < blen && body[q] == '#' && body[q + 1] == '#');
                    if (!prev_was_paste && !np) out.putc(' ');
                    i = q;
                    continue;
                }
                if (c == '"' || (c == '\'' && !pp_is_digit_sep_quote(body, i, 0u))) {
                    prev_was_paste = false;
                    char q = (char)c;
                    char* ob = out.buf; uint32_t oc = out.cap; uint32_t ol = out.len;
                    if (ol < oc) ob[ol] = q; else out.overflow = true;
                    ol++; i++;
                    while (i < blen && body[i] != q) {
                        if (body[i] == '\\' && i + 1 < blen) {
                            if (ol < oc) ob[ol] = body[i]; else out.overflow = true;
                            ol++; i++;
                            if (ol < oc) ob[ol] = body[i]; else out.overflow = true;
                            ol++; i++;
                        } else {
                            if (ol < oc) ob[ol] = body[i]; else out.overflow = true;
                            ol++; i++;
                        }
                    }
                    if (i < blen) {
                        if (ol < oc) ob[ol] = body[i]; else out.overflow = true;
                        ol++; i++;
                    }
                    out.len = ol;
                    continue;
                }
                if (c == '#') {
                    // Check for `# __VA_OPT__(...)` before calling pp_iter_subst_hash_ni
                    if (m.is_variadic && !(i + 1 < blen && body[i + 1] == '#')) {
                        uint32_t q = i + 1u;
                        while (q < blen && (body[q] == ' ' || body[q] == '\t')) q++;
                        if (q + 10u <= blen && body[q] == '_' && dev_streq_cstr(body + q, 10u, "__VA_OPT__") &&
                            (q + 10u == blen || !is_ident_cont_ch((unsigned char)body[q + 10u]))) {
                            uint32_t os = 0, oe = 0, ao = 0;
                            int rc = pp_parse_va_opt_ni(body, blen, q + 10u, os, oe, ao);
                            if (rc != 0) {
                                pp_emit_va_opt_diag_ni(ctx, f.cur_line, rc);
                                prev_was_paste = false; f.sub_flags &= ~8u; i = ao; continue;
                            }
                            uint8_t vst = (f.sub_flags >> 4) & 3u;
                            if (vst == 0u) {
                                int va_idx = m.num_params;
                                if (va_idx >= f.u.subst.nargs || !pp_slice_has_tokens_ni(f.u.subst.arg_buf + f.u.subst.arg_off[va_idx], f.u.subst.arg_len[va_idx])) {
                                    vst = 1u; f.sub_flags = (f.sub_flags & ~0x30u) | 0x10u;
                                } else if (!pp_slice_needs_expand_fast(f.u.subst.arg_buf + f.u.subst.arg_off[va_idx], f.u.subst.arg_len[va_idx], st, bloom, ctx.gbloom, ctx.deps, hmask)) {
                                    vst = 2u; f.sub_flags = (f.sub_flags & ~0x30u) | 0x20u;
                                } else if (sp + 1 < PP_ITER_MAX_STK) {
                                    uint32_t cm = scr.mark(), ccap = 0;
                                    char* cbuf = scr.alloc(2048u, ccap);
                                    if (ccap > 1u) {
                                        f.sub_flags = (f.sub_flags & ~2u) | (prev_was_paste ? 2u : 0u);
                                        f.i = i; f.out = out;
                                        PpIterFrame& cf = stk[sp + 1];
                                        cf.kind = ITF_SCAN; cf.pop_act = POP_VA_OPT_CHECK; cf.depth = f.depth + 1u; cf.sub_flags = 0;
                                        cf.cur_line = f.cur_line; cf.scr_mark = cm; cf.i = 0;
                                        cf.in = f.u.subst.arg_buf + f.u.subst.arg_off[va_idx];
                                        cf.in_len = f.u.subst.arg_len[va_idx];
                                        cf.out = PpOutBuf{cbuf, ccap - 1u, 0u, false};
                                        cf.hs = f.hs; cf.hs_len = f.hs_len;
                                        cf.u.scan.skips = nullptr; cf.u.scan.num_skips = 0; cf.u.scan.sk_idx = 0; cf.u.scan.next_sk_s = UINT32_MAX;
                                        cf.u.scan.last_fmid = -1; cf.u.scan.last_fout_l = 0;
                                        sp++; pushed = true; break;
                                    }
                                    vst = 2u; f.sub_flags = (f.sub_flags & ~0x30u) | 0x20u;
                                } else {
                                    vst = 2u; f.sub_flags = (f.sub_flags & ~0x30u) | 0x20u;
                                }
                            }
                            prev_was_paste = false; f.sub_flags &= ~8u;
                            if (vst != 2u || os >= oe) {
                                out.puts("\"\"", 2u);
                                i = ao; continue;
                            }
                            if (sp + 1 < PP_ITER_MAX_STK) {
                                uint32_t tm = scr.mark(), tcap = 0;
                                char* tbuf = scr.alloc(2048u, tcap);
                                if (tcap > 1u) {
                                    f.sub_flags &= ~10u;
                                    f.i = ao; f.out = out;
                                    PpIterFrame& cf = stk[sp + 1];
                                    cf.kind = ITF_SUBST; cf.pop_act = POP_VA_OPT_STR; cf.depth = f.depth;
                                    cf.sub_flags = (has_hash ? 1u : 0u) | (f.sub_flags & 0x30u);
                                    cf.cur_line = f.cur_line; cf.scr_mark = tm; cf.i = 0;
                                    cf.in = body + os; cf.in_len = oe - os;
                                    cf.out = PpOutBuf{tbuf, tcap - 1u, 0u, false};
                                    cf.hs = f.hs; cf.hs_len = f.hs_len;
                                    cf.u.subst = f.u.subst;
                                    cf.u.subst.skips = nullptr; cf.u.subst.n_skips = 0u;
                                    for (int mk = 0; mk < 6; mk++) cf.u.subst.arg_memo_st[mk] = 0;
                                    sp++; pushed = true; break;
                                }
                            }
                            out.puts("\"\"", 2u);
                            i = ao; continue;
                        }
                    }
                    f.out = out;
                    pp_iter_subst_hash_ni(m, sh, body, blen, i, f, prev_was_paste);
                    out = f.out;
                    continue;
                }
                if (PP_CC[c] == 1) {
                    int pidx = -1;
                    char* __restrict__ ob = out.buf; uint32_t oc = out.cap; uint32_t ol = out.len;
                    if (ol < oc) ob[ol] = (char)c;
                    ol++;
                    uint32_t j = i + 1;
                    if (p_fchar_mask & (1ULL << (c & 63u))) {
                        uint64_t ih = 14695981039346656037ULL;
                        ih ^= c; ih *= 1099511628211ULL;
                        while (j < blen) {
                            unsigned char ch = (unsigned char)__ldg(body + j);
                            if ((uint32_t)(PP_CC[ch] - 1u) >= 2u) break;
                            ih ^= ch; ih *= 1099511628211ULL;
                            if (ol < oc) ob[ol] = (char)ch;
                            ol++; j++;
                        }
                        if (!(j < blen && pp_is_lit_prefix_for_quote(body + i, j - i, __ldg(body + j)))) {
                            pidx = pp_find_param_idx(m, sh, body + i, j - i, ih);
                        }
                    } else {
                        while (j < blen) {
                            unsigned char ch = (unsigned char)__ldg(body + j);
                            if ((uint32_t)(PP_CC[ch] - 1u) >= 2u) break;
                            if (ol < oc) ob[ol] = (char)ch;
                            ol++; j++;
                        }
                    }
                    if (j < blen && pp_is_lit_prefix_for_quote(body + i, j - i, __ldg(body + j))) {
                        bool was_lhs_pm = (f.sub_flags & 8u) != 0u;
                        prev_was_paste = false;
                        f.sub_flags &= ~8u;
                        if (was_lhs_pm && out.len > 0 && out.len <= out.cap &&
                            pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], c)) {
                            out.putc(' ');
                            pp_out_puts_fast(out, body + i, j - i);
                        } else {
                            if (ol > oc) out.overflow = true;
                            out.len = ol;
                        }
                        char q = __ldg(body + j);
                        out.putc(q); j++;
                        while (j < blen && __ldg(body + j) != q) {
                            char qc = __ldg(body + j);
                            if (qc == '\\' && j + 1 < blen) {
                                out.putc(qc); j++;
                                out.putc(__ldg(body + j)); j++;
                            } else {
                                out.putc(qc); j++;
                            }
                        }
                        if (j < blen) { out.putc(__ldg(body + j)); j++; }
                        i = j; continue;
                    }
                    if (m.is_variadic && c == '_' && (j - i) == 10u && dev_streq_cstr(body + i, 10u, "__VA_OPT__")) {
                        uint32_t os = 0, oe = 0, ao = 0;
                        int rc = pp_parse_va_opt_ni(body, blen, j, os, oe, ao);
                        if (rc != 0) {
                            pp_emit_va_opt_diag_ni(ctx, f.cur_line, rc);
                            prev_was_paste = false; f.sub_flags &= ~8u; i = ao; continue;
                        }
                        uint8_t vst = (f.sub_flags >> 4) & 3u;
                        if (vst == 0u) {
                            int va_idx = m.num_params;
                            if (va_idx >= f.u.subst.nargs || !pp_slice_has_tokens_ni(f.u.subst.arg_buf + f.u.subst.arg_off[va_idx], f.u.subst.arg_len[va_idx])) {
                                vst = 1u; f.sub_flags = (f.sub_flags & ~0x30u) | 0x10u;
                            } else if (!pp_slice_needs_expand_fast(f.u.subst.arg_buf + f.u.subst.arg_off[va_idx], f.u.subst.arg_len[va_idx], st, bloom, ctx.gbloom, ctx.deps, hmask)) {
                                vst = 2u; f.sub_flags = (f.sub_flags & ~0x30u) | 0x20u;
                            } else if (sp + 1 < PP_ITER_MAX_STK) {
                                uint32_t cm = scr.mark(), ccap = 0;
                                char* cbuf = scr.alloc(2048u, ccap);
                                if (ccap > 1u) {
                                    f.sub_flags = (f.sub_flags & ~2u) | (prev_was_paste ? 2u : 0u);
                                    f.i = i; f.out = out;
                                    PpIterFrame& cf = stk[sp + 1];
                                    cf.kind = ITF_SCAN; cf.pop_act = POP_VA_OPT_CHECK; cf.depth = f.depth + 1u; cf.sub_flags = 0;
                                    cf.cur_line = f.cur_line; cf.scr_mark = cm; cf.i = 0;
                                    cf.in = f.u.subst.arg_buf + f.u.subst.arg_off[va_idx];
                                    cf.in_len = f.u.subst.arg_len[va_idx];
                                    cf.out = PpOutBuf{cbuf, ccap - 1u, 0u, false};
                                    cf.hs = f.hs; cf.hs_len = f.hs_len;
                                    cf.u.scan.skips = nullptr; cf.u.scan.num_skips = 0; cf.u.scan.sk_idx = 0; cf.u.scan.next_sk_s = UINT32_MAX;
                                    cf.u.scan.last_fmid = -1; cf.u.scan.last_fout_l = 0;
                                    sp++; pushed = true; break;
                                }
                                vst = 2u; f.sub_flags = (f.sub_flags & ~0x30u) | 0x20u;
                            } else {
                                vst = 2u; f.sub_flags = (f.sub_flags & ~0x30u) | 0x20u;
                            }
                        }
                        bool np = false;
                        if (has_hash) {
                            uint32_t q = ao;
                            while (q < blen && (body[q] == ' ' || body[q] == '\t')) q++;
                            np = (q + 1 < blen && body[q] == '#' && body[q + 1] == '#');
                        }
                        bool was_lhs_pm = (f.sub_flags & 8u) != 0u;
                        bool had_prev_paste = prev_was_paste;
                        prev_was_paste = false;
                        f.sub_flags &= ~8u;
                        if (vst != 2u || os >= oe) {
                            if (!had_prev_paste && np) f.sub_flags |= 8u;
                            i = ao; continue;
                        }
                        if (sp + 1 < PP_ITER_MAX_STK) {
                            if ((!had_prev_paste || was_lhs_pm) && out.len > 0 && out.len <= out.cap &&
                                pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], (unsigned char)body[os])) {
                                out.putc(' ');
                            }
                            f.sub_flags &= ~10u;
                            f.u.subst.arg_s0 = out.len;
                            f.i = ao; f.out = out;
                            PpIterFrame& cf = stk[sp + 1];
                            cf.kind = ITF_SUBST; cf.pop_act = POP_VA_OPT_SUBST; cf.depth = f.depth;
                            cf.sub_flags = (has_hash ? 1u : 0u) | (had_prev_paste ? 2u : 0u) | (f.sub_flags & 0x30u) |
                                           ((!had_prev_paste && np) ? 0x40u : 0u) | (np ? 0x80u : 0u);
                            cf.cur_line = f.cur_line; cf.scr_mark = 0; cf.i = 0;
                            cf.in = body + os; cf.in_len = oe - os;
                            cf.out = out;
                            cf.hs = f.hs; cf.hs_len = f.hs_len;
                            cf.u.subst = f.u.subst;
                            cf.u.subst.skips = nullptr; cf.u.subst.n_skips = 0u;
                            for (int mk = 0; mk < 6; mk++) cf.u.subst.arg_memo_st[mk] = 0;
                            sp++; pushed = true; break;
                        }
                        i = ao; continue;
                    }
                    bool np = false;
                    if (has_hash) {
                        uint32_t q = j;
                        while (q < blen && (body[q] == ' ' || body[q] == '\t')) q++;
                        np = (q + 1 < blen && body[q] == '#' && body[q + 1] == '#');
                    }
                    bool paste_adj = prev_was_paste || np;
                    bool was_lhs_pm = (f.sub_flags & 8u) != 0u;
                    bool had_prev_paste = prev_was_paste;
                    prev_was_paste = false;
                    f.sub_flags &= ~8u;
                    if (pidx >= 0) {
                        if (pidx < f.u.subst.nargs) {
                            if (paste_adj) {
                                const char* a = f.u.subst.arg_buf + f.u.subst.arg_off[pidx];
                                uint32_t al = f.u.subst.arg_len[pidx];
                                while (al > 0 && is_space_ch((unsigned char)*a)) { a++; al--; }
                                while (al > 0 && is_space_ch((unsigned char)a[al - 1])) al--;
                                if (al == 0) {
                                    if (!had_prev_paste && np) f.sub_flags |= 8u;
                                } else {
                                    if ((!had_prev_paste || was_lhs_pm) && out.len > 0 && out.len <= out.cap &&
                                        pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], (unsigned char)a[0])) {
                                        out.putc(' ');
                                    }
                                    pp_out_puts_fast(out, a, al);
                                }
                            } else if (pidx < 6 && f.u.subst.arg_memo_st[pidx]) {
                                if (f.u.subst.arg_memo_len[pidx] > 0 && out.len > 0 && out.len <= out.cap &&
                                    pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], (unsigned char)out.buf[f.u.subst.arg_memo_off[pidx]])) {
                                    out.putc(' ');
                                }
                                uint32_t ms = out.len;
                                pp_out_puts_fast(out, out.buf + f.u.subst.arg_memo_off[pidx], f.u.subst.arg_memo_len[pidx]);
                                if (f.u.subst.arg_memo_st[pidx] == 2 && !out.overflow && out.len <= out.cap && f.u.subst.n_skips < 16) {
                                    uint32_t q = j;
                                    while (q < blen && (body[q] == ' ' || body[q] == '\t')) q++;
                                    if (q >= blen || body[q] != '(') {
                                        if (!f.u.subst.skips) {
                                            uint32_t scap = 0;
                                            f.u.subst.skips = (PpSpanSkip*)scr.alloc(16u * sizeof(PpSpanSkip), scap);
                                            if (scap < 16u * sizeof(PpSpanSkip)) f.u.subst.skips = nullptr;
                                        }
                                        if (f.u.subst.skips) f.u.subst.skips[f.u.subst.n_skips++] = {ms, out.len};
                                    }
                                }
                            } else {
                                const char* a = f.u.subst.arg_buf + f.u.subst.arg_off[pidx];
                                uint32_t al = f.u.subst.arg_len[pidx];
                                while (al > 0 && is_space_ch((unsigned char)*a)) { a++; al--; }
                                while (al > 0 && is_space_ch((unsigned char)a[al - 1])) al--;
                                uint32_t s0 = out.len;
                                bool was_pre = (pidx < 32 && (f.u.subst.pre_exp_mask & (1u << pidx)) != 0u);
                                if (al == 0 || was_pre || !pp_slice_needs_expand_fast(a, al, st, bloom, ctx.gbloom, ctx.deps, hmask)) {
                                    if (al > 0) {
                                        if (out.len > 0 && out.len <= out.cap &&
                                            pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], (unsigned char)a[0])) {
                                            out.putc(' ');
                                            s0 = out.len;
                                        }
                                        pp_out_puts_fast(out, a, al);
                                    }
                                    if (pidx < 6 && !out.overflow && out.len <= out.cap) {
                                        uint32_t alen = out.len - s0;
                                        uint8_t mst = 1;
                                        if (alen >= 32u && (was_pre || pp_is_clean_span(out.buf + s0, alen))) {
                                            mst = 2;
                                            uint32_t q = j;
                                            while (q < blen && (body[q] == ' ' || body[q] == '\t')) q++;
                                            if ((q >= blen || body[q] != '(') && f.u.subst.n_skips < 16) {
                                                if (!f.u.subst.skips) {
                                                    uint32_t scap = 0;
                                                    f.u.subst.skips = (PpSpanSkip*)scr.alloc(16u * sizeof(PpSpanSkip), scap);
                                                    if (scap < 16u * sizeof(PpSpanSkip)) f.u.subst.skips = nullptr;
                                                }
                                                if (f.u.subst.skips) f.u.subst.skips[f.u.subst.n_skips++] = {s0, out.len};
                                            }
                                        }
                                        f.u.subst.arg_memo_off[pidx] = s0;
                                        f.u.subst.arg_memo_len[pidx] = alen;
                                        f.u.subst.arg_memo_st[pidx]  = mst;
                                    }
                                } else if (sp + 1 < PP_ITER_MAX_STK) {
                                    if (out.len > 0 && out.len <= out.cap) {
                                        unsigned char prev_c = (unsigned char)out.buf[out.len - 1];
                                        if (!is_space_ch(prev_c) && prev_c != '(' && prev_c != ',' && prev_c != ';') {
                                            out.putc(' ');
                                            s0 = out.len;
                                        }
                                    }
                                    f.sub_flags = (f.sub_flags & ~10u);
                                    f.u.subst.cur_pidx = (uint8_t)pidx;
                                    f.u.subst.arg_s0   = s0;
                                    f.u.subst.post_j   = j;
                                    f.i = j; f.out = out;
                                    PpIterFrame& cf = stk[sp + 1];
                                    cf.kind = ITF_SCAN; cf.pop_act = POP_SUBST_ARG; cf.depth = f.depth + 1u; cf.sub_flags = 0;
                                    cf.cur_line = f.cur_line; cf.scr_mark = 0; cf.i = 0; cf.in_len = al;
                                    cf.in = a; cf.out = out; cf.hs = f.hs; cf.hs_len = f.hs_len;
                                    cf.u.scan.skips = nullptr; cf.u.scan.num_skips = 0; cf.u.scan.sk_idx = 0; cf.u.scan.next_sk_s = UINT32_MAX;
                                    cf.u.scan.last_fmid = -1; cf.u.scan.last_fout_l = 0;
                                    sp++; pushed = true; break;
                                }
                            }
                        } else if (!had_prev_paste && np) {
                            f.sub_flags |= 8u;
                        }
                        if (!np && j < blen && out.len > 0 && out.len <= out.cap &&
                            pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], (unsigned char)body[j])) {
                            out.putc(' ');
                        }
                    } else {
                        if (was_lhs_pm && out.len > 0 && out.len <= out.cap &&
                            pp_tokens_would_fuse((unsigned char)out.buf[out.len - 1], c)) {
                            out.putc(' ');
                            pp_out_puts_fast(out, body + i, j - i);
                        } else {
                            if (ol > oc) out.overflow = true;
                            out.len = ol;
                        }
                    }
                    i = j; continue;
                }
                if (is_digit_ch(c)) {
                    prev_was_paste = false;
                    char* ob = out.buf; uint32_t oc = out.cap; uint32_t ol = out.len;
                    if (ol < oc) ob[ol] = (char)c; else out.overflow = true;
                    ol++;
                    uint32_t j = i + 1;
                    while (j < blen) {
                        unsigned char nc = (unsigned char)body[j];
                        if (nc == '\'' && j + 1 < blen && is_ident_cont_ch((unsigned char)body[j + 1])) {
                            if (ol < oc) ob[ol] = '\''; else out.overflow = true;
                            ol++; j++;
                            if (ol < oc) ob[ol] = body[j]; else out.overflow = true;
                            ol++; j++;
                            continue;
                        }
                        if (is_ident_cont_ch(nc) || nc == '.') {
                            if (ol < oc) ob[ol] = (char)nc; else out.overflow = true;
                            ol++; j++;
                        } else break;
                    }
                    out.len = ol;
                    i = j; continue;
                }
                prev_was_paste = false;
                out.putc((char)c);
                i++;
            }
            if (pushed) continue;
            f.out = out;

            if (f.pop_act != POP_VA_OPT_SUBST && f.pop_act != POP_VA_OPT_STR) {
                char* sub_buf = out.buf;
                uint32_t sub_actual = (out.len <= out.cap) ? out.len : out.cap;
                PpSpanSkip* skips = f.u.subst.skips;
                int n_skips = (int)f.u.subst.n_skips;
                int32_t smid = f.u.subst.mid;
                uint32_t smark = f.scr_mark;
                if (!skips) scr.pos = smark + ((sub_actual + 7u) & ~7u);

                if (sub_actual <= 64u && !pp_slice_needs_expand_fast(sub_buf, sub_actual, st, bloom, ctx.gbloom, ctx.deps, hmask)) {
                    PpOutBuf& pout = stk[sp - 1].out;
                    pp_out_puts_fast(pout, sub_buf, sub_actual);
                    f.out = pout;
                    scr.restore(smark);
                } else {
                    uint32_t hcap = 0;
                    int32_t* new_hs = (int32_t*)scr.alloc(PP_MAX_HIDESET * sizeof(int32_t), hcap);
                    const int32_t* rescan_hs = f.hs;
                    int rescan_hs_len = f.hs_len;
                    if (hcap >= PP_MAX_HIDESET * sizeof(int32_t)) {
                        for (int k = 0; k < f.hs_len && k < PP_MAX_HIDESET; k++) new_hs[k] = f.hs[k];
                        if (rescan_hs_len < (int)PP_MAX_HIDESET) new_hs[rescan_hs_len++] = smid;
                        rescan_hs = new_hs;
                    }
                    f.kind      = ITF_SCAN;
                    f.depth     = f.depth + 1u;
                    f.sub_flags = 4u;
                    f.scr_mark  = smark;
                    f.i         = 0u;
                    f.in_len    = sub_actual;
                    f.in        = sub_buf;
                    f.out       = stk[sp - 1].out;
                    f.hs        = rescan_hs;
                    f.hs_len    = (int16_t)rescan_hs_len;
                    f.u.scan.skips     = skips;
                    f.u.scan.num_skips = (uint8_t)n_skips;
                    f.u.scan.sk_idx    = 0;
                    f.u.scan.next_sk_s = (skips && n_skips > 0) ? skips[0].s : UINT32_MAX;
                    f.u.scan.last_fmid = -1;
                    f.u.scan.last_fout_l = 0;
                    continue;
                }
            }
        }

        // ===== POP HANDLER =====
        uint8_t pact = f.pop_act;
        if (pact == POP_ROOT) {
            root_out = f.out;
            break;
        }
        PpOutBuf child_out = f.out;
        uint32_t child_smark = f.scr_mark;
        uint8_t  child_sflags = f.sub_flags;
        sp--;
        PpIterFrame& p = stk[sp];
        if (pact == POP_VA_OPT_CHECK) {
            uint32_t cl = (child_out.len <= child_out.cap) ? child_out.len : child_out.cap;
            bool non_empty = pp_slice_has_tokens_ni(child_out.buf, cl);
            p.sub_flags = (p.sub_flags & ~0x30u) | (non_empty ? 0x20u : 0x10u);
            scr.restore(child_smark);
            continue;
        }
        if (pact == POP_VA_OPT_STR) {
            uint32_t sl = (child_out.len <= child_out.cap) ? child_out.len : child_out.cap;
            pp_emit_arg_stringified(child_out.buf, 0u, sl, true, p.out);
            scr.restore(child_smark);
            continue;
        }
        p.out = child_out;

        if (pact == POP_VA_OPT_SUBST) {
            if (p.out.len == p.u.subst.arg_s0) {
                if (child_sflags & 0x40u) p.sub_flags |= 8u;
            } else if (!(child_sflags & 0x80u) && p.i < p.in_len && p.out.len > 0 && p.out.len <= p.out.cap &&
                       pp_tokens_would_fuse((unsigned char)p.out.buf[p.out.len - 1], (unsigned char)p.in[p.i])) {
                p.out.putc(' ');
            }
        } else if (pact == POP_SUBST_ARG) {
            int pidx = (int)p.u.subst.cur_pidx;
            if (pidx < 6 && !p.out.overflow && p.out.len <= p.out.cap) {
                uint32_t s0   = p.u.subst.arg_s0;
                uint32_t alen = p.out.len - s0;
                uint8_t  mst  = 1;
                if (alen >= 32u && pp_is_clean_span(p.out.buf + s0, alen)) {
                    mst = 2;
                    uint32_t q = p.u.subst.post_j;
                    while (q < p.in_len && (p.in[q] == ' ' || p.in[q] == '\t')) q++;
                    if ((q >= p.in_len || p.in[q] != '(') && p.u.subst.n_skips < 16) {
                        if (!p.u.subst.skips) {
                            uint32_t scap = 0;
                            p.u.subst.skips = (PpSpanSkip*)scr.alloc(16u * sizeof(PpSpanSkip), scap);
                            if (scap < 16u * sizeof(PpSpanSkip)) p.u.subst.skips = nullptr;
                        }
                        if (p.u.subst.skips) p.u.subst.skips[p.u.subst.n_skips++] = {s0, p.out.len};
                    }
                }
                p.u.subst.arg_memo_off[pidx] = s0;
                p.u.subst.arg_memo_len[pidx] = alen;
                p.u.subst.arg_memo_st[pidx]  = mst;
            }
            if (p.u.subst.post_j < p.in_len && p.out.len > 0 && p.out.len <= p.out.cap &&
                pp_tokens_would_fuse((unsigned char)p.out.buf[p.out.len - 1], (unsigned char)p.in[p.u.subst.post_j])) {
                p.out.putc(' ');
            }
        } else if (pact == POP_NRSEG_ARG) {
            int pidx = (int)p.u.nrseg.cur_pidx;
            if (pidx < 6 && !p.out.overflow && p.out.len <= p.out.cap) {
                p.u.nrseg.p_off[pidx] = p.u.nrseg.arg_s0;
                p.u.nrseg.p_len[pidx] = p.out.len - p.u.nrseg.arg_s0;
                p.u.nrseg.p_st[pidx]  = 2;
            }
        } else if (pact == POP_PAREN_DONE) {
            if (p.u.scan.call_flags & CF_PAREN_WRAP) p.out.putc(')');
            p.out.putc(' ');
            scr.restore(p.u.scan.call_arg_mark);
            scr.restore(p.u.scan.call_alias_mark);
        } else if (pact == POP_NRSEG_DONE) {
            p.out.putc(' ');
            scr.restore(p.u.scan.call_arg_mark);
            scr.restore(p.u.scan.call_alias_mark);
        } else {
            pp_iter_pop_call_ni(ctx, stk, sp, pact);
        }
    }
}

