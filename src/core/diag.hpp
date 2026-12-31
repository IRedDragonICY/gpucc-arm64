#pragma once
#include <stdint.h>
#include <stddef.h>

// ============================================================
// Shared GPU/Host Diagnostic Record & Zero-Stack Device Helpers
// ============================================================

static constexpr uint32_t GPU_MAX_DIAGS = 512u;

enum DiagSeverity : uint8_t {
    DIAG_NONE    = 0,
    DIAG_NOTE    = 1,
    DIAG_WARNING = 2,
    DIAG_ERROR   = 3
};

enum DiagStage : uint8_t {
    DSTG_PP_RAW  = 0, // raw_file_id (>=0 VFS fid or <=-2 vfile id) + byte_off in vfs.d_data
    DSTG_PP_EXP  = 1, // byte_off in ts.d_src
    DSTG_LEX     = 2, // byte_off in ts.d_src
    DSTG_BRACE   = 3, // byte_off in ts.d_src
    DSTG_DECL    = 4, // byte_off in ts.d_src (0x40000000u bit => pch_ts.d_src)
    DSTG_CODEGEN = 5  // byte_off in ts.d_src (0x40000000u bit => pch_ts.d_src)
};

struct GpuDiagRec {
    uint32_t tu_id;
    int32_t  raw_file_id;   // >=0 VFS fid or <=-2 vfile id for DSTG_PP_RAW; -1 when byte_off is in ts.d_src
    uint32_t byte_off;      // raw vfs.d_data offset (DSTG_PP_RAW) or ts.d_src offset (0x40000000u => pch_ts.d_src)
    uint32_t tok_len;       // offending token/span length in bytes
    uint32_t line_override; // optional >0 1-based line override (e.g. #line-adjusted line in PP)
    uint32_t col_override;  // optional >0 1-based column override
    uint8_t  severity;      // DiagSeverity
    uint8_t  stage;         // DiagStage
    uint16_t code;          // optional diagnostic ID
    char     msg[132];      // NUL-terminated human-readable message (sizeof(GpuDiagRec) == 160)
};

static_assert(sizeof(GpuDiagRec) == 160, "GpuDiagRec must remain 160 bytes");

struct GpuDiagArena {
    GpuDiagRec* d_recs = nullptr;
    uint32_t*   d_cnt  = nullptr;
    uint32_t    cap    = 0;
};

#ifdef __CUDACC__
__device__ __forceinline__ void diag_buf_put_cstr(char* dst, uint32_t cap, uint32_t& pos, const char* s) {
    if (!s || cap == 0) return;
    while (*s && pos + 1u < cap) {
        dst[pos++] = *s++;
    }
    dst[pos] = '\0';
}

__device__ __forceinline__ void diag_buf_put_slice(
    char* dst, uint32_t cap, uint32_t& pos, const char* s, uint32_t len, uint32_t max_take = 48u)
{
    if (!s || cap == 0) return;
    uint32_t take = (len < max_take) ? len : max_take;
    for (uint32_t i = 0; i < take && pos + 1u < cap; i++) {
        char c = s[i];
        if (c == '\n' || c == '\r' || c == '\0') break;
        dst[pos++] = c;
    }
    dst[pos] = '\0';
}

__device__ __forceinline__ void diag_buf_put_char(char* dst, uint32_t cap, uint32_t& pos, char c) {
    if (cap == 0) return;
    if (pos + 1u < cap) dst[pos++] = c;
    dst[pos] = '\0';
}

__device__ __forceinline__ void diag_buf_put_i64(char* dst, uint32_t cap, uint32_t& pos, int64_t v) {
    if (cap == 0) return;
    uint64_t uv = 0;
    if (v < 0) {
        if (pos + 1u < cap) dst[pos++] = '-';
        uv = (uint64_t)(-(v + 1)) + 1ULL;
    } else {
        uv = (uint64_t)v;
    }
    char tmp[24];
    uint32_t n = 0;
    do {
        tmp[n++] = (char)('0' + (uv % 10ULL));
        uv /= 10ULL;
    } while (uv != 0ULL && n < 23u);
    while (n > 0 && pos + 1u < cap) {
        dst[pos++] = tmp[--n];
    }
    dst[pos] = '\0';
}

__device__ inline int32_t diag_alloc_slot(GpuDiagRec* recs, uint32_t* cnt, uint32_t cap) {
    if (!recs || !cnt || cap == 0) return -1;
    // Fast non-atomic read check before atomicAdd when arena is saturated
    if (*((const volatile uint32_t*)cnt) >= cap) return -1;
    uint32_t idx = atomicAdd(cnt, 1u);
    if (idx >= cap) return -1;
    return (int32_t)idx;
}

__device__ inline void diag_emit_raw(
    GpuDiagRec* recs, uint32_t* cnt, uint32_t cap,
    uint32_t tu_id, uint8_t sev, uint8_t stage,
    int32_t raw_fid, uint32_t byte_off, uint32_t tok_len,
    uint32_t line_ov, uint32_t col_ov, const char* msg)
{
    int32_t idx = diag_alloc_slot(recs, cnt, cap);
    if (idx < 0) return;
    GpuDiagRec& r = recs[idx];
    r.tu_id         = tu_id;
    r.raw_file_id   = raw_fid;
    r.byte_off      = byte_off;
    r.tok_len       = tok_len;
    r.line_override = line_ov;
    r.col_override  = col_ov;
    r.severity      = sev;
    r.stage         = stage;
    r.code          = 0;
    uint32_t pos    = 0;
    r.msg[0]        = '\0';
    diag_buf_put_cstr(r.msg, sizeof(r.msg), pos, msg);
}

__device__ inline void diag_emit_tok(
    GpuDiagRec* recs, uint32_t* cnt, uint32_t cap,
    uint32_t tu_id, uint8_t sev, uint8_t stage,
    uint32_t pp_off, uint32_t tok_len, const char* msg)
{
    diag_emit_raw(recs, cnt, cap, tu_id, sev, stage, -1, pp_off, tok_len, 0u, 0u, msg);
}

__device__ inline void diag_emit_tok_slice(
    GpuDiagRec* recs, uint32_t* cnt, uint32_t cap,
    uint32_t tu_id, uint8_t sev, uint8_t stage,
    uint32_t pp_off, uint32_t tok_len,
    const char* prefix, const char* slice_ptr, uint32_t slice_len, const char* suffix)
{
    int32_t idx = diag_alloc_slot(recs, cnt, cap);
    if (idx < 0) return;
    GpuDiagRec& r = recs[idx];
    r.tu_id         = tu_id;
    r.raw_file_id   = -1;
    r.byte_off      = pp_off;
    r.tok_len       = tok_len;
    r.line_override = 0u;
    r.col_override  = 0u;
    r.severity      = sev;
    r.stage         = stage;
    r.code          = 0;
    uint32_t pos    = 0;
    r.msg[0]        = '\0';
    diag_buf_put_cstr(r.msg, sizeof(r.msg), pos, prefix);
    diag_buf_put_slice(r.msg, sizeof(r.msg), pos, slice_ptr, slice_len);
    diag_buf_put_cstr(r.msg, sizeof(r.msg), pos, suffix);
}
#endif // __CUDACC__
