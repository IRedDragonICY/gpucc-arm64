#pragma once
#include "core/c_types.hpp"
#include <cstdint>

struct DeferredFuncDecl {
    uint32_t tu_id;
    uint32_t start_pos;
    uint32_t end_pos;    // token after ';' (proto) or body_s '{' (def)
    uint32_t body_e;     // matching '}' (def) or UINT32_MAX (proto)
    uint32_t sym_id;     // pre-allocated SymRec index in env.syms[]
    uint32_t job_slot;   // pre-allocated FuncJob index in my_jobs[] (UINT32_MAX if proto)
    uint8_t  is_def;
    uint8_t  skip;       // 0 = active, 1 = skipped/superseded, 2 = check-only duplicate proto
    uint16_t quick_flags;
    uint32_t prev_ref = UINT32_MAX; // UINT32_MAX = none; bit31=1: old_didx, bit31=0: old_tid; bits 29..30: old_pflags
};

__host__ __device__ inline uint32_t encode_func_prev_ref(uint32_t old_tid, uint32_t old_didx, uint8_t old_sym_flags) {
    uint32_t pf = (uint32_t)(old_sym_flags & 3u);
    if (old_tid == UINT32_MAX) {
        return 0x80000000u | (pf << 29) | (old_didx & 0x1FFFFFFFu);
    }
    return (pf << 29) | (old_tid & 0x1FFFFFFFu);
}

struct DeferredStructDef {
    uint32_t tu_id;
    uint32_t tid;        // pre-allocated TypeRec index (TY_STRUCT / TY_UNION, is_complete = 0)
    uint32_t lbrace;     // token index of '{'
    uint32_t rbrace;     // matching '}'
    uint16_t sflags;     // outer_flags | trailing attrs (SF_PACKED)
    uint16_t salign;     // outer/trailing align_ov
    uint8_t  is_union;
    uint8_t  done;       // 0 = pending, 1 = parsed & laid out (or resolved on-demand in Phase 3A!)
    uint8_t  parsed;     // 1 = field list parsed in Phase 3B-Struct Part 1 (ready for Part 2 layout!)
    uint8_t  pack_align; // active #pragma pack(N) alignment cap at struct definition site!
};

struct DeferredGlobalInit {
    uint32_t tu_id;
    uint32_t sid;
    uint32_t decl_tid;
    uint32_t doff;
    uint32_t sz;
    uint32_t al;
    uint32_t lbrace;
    uint32_t rbrace;
    uint8_t  vsec;
    uint8_t  pad[3]; // pad[0]: 0=normal, 1=positional braced-array slice [lbrace,rbrace), 255=expanded/skip
};

// Multi-Warp Giant-TU Phase 3A Pre-Scan Records (read-only parallel token classification across GIANT_W warps!)
static constexpr uint32_t GIANT_W           = 16u;
static constexpr uint32_t MAX_GIANT_TUS     = 192u;
static constexpr uint32_t MAX_PRE_PER_CHUNK = 3072u;

enum PreDeclKind : uint8_t {
    PRE_NONE        = 0,
    PRE_FUNC        = 1,
    PRE_STRUCT      = 2,
    PRE_FWD_TAG     = 3,
    PRE_SERIAL      = 4,
    PRE_TYPEDEF     = 5,
    PRE_EXTERN_VAR  = 6,
    PRE_ENUM        = 7,
    PRE_ADDRESSABLE   = 8,
    PRE_TOP_ASM       = 9,
    PRE_EXTERN_TYPEOF = 10
};

struct PreDeclItem {
    uint32_t start_pos;
    uint32_t end_pos;
    uint32_t aux0;
    uint32_t aux1;
    uint32_t meta;
    uint32_t extra; // tag_tok when is_typedef && has_tag
};

struct DeclScratchHdr {
    uint32_t           field_sp;
    uint32_t           param_sp;
    FuncParamRec*      pbuf;
    uint32_t           param_cap;
    FieldRec*          fbuf;
    uint32_t           field_cap;
    DeferredFuncDecl*  deferred_arr;
    DeferredStructDef* deferred_structs;
    uint32_t*          deferred_struct_cnt;
    uint32_t           max_deferred_structs;
    uint32_t           cur_tu_id;
    uint32_t           is_hdr_only;
};

struct DeclScratch {
    uint32_t           field_sp;
    uint32_t           param_sp;
    FuncParamRec*      pbuf;
    uint32_t           param_cap;
    FieldRec*          fbuf;
    uint32_t           field_cap;
    DeferredFuncDecl*  deferred_arr;
    DeferredStructDef* deferred_structs;
    uint32_t*          deferred_struct_cnt;
    uint32_t           max_deferred_structs;
    uint32_t           cur_tu_id;
    uint32_t           is_hdr_only;
    FieldRec           field_stack[2048];
    FuncParamRec       param_stack[256];

#ifdef __CUDACC__
    __device__ __forceinline__ void init(
        DeferredFuncDecl* def = nullptr,
        DeferredStructDef* dstr = nullptr, uint32_t* dstr_cnt = nullptr,
        uint32_t max_dstr = 0, uint32_t tu_id = 0)
    {
        field_sp             = 0;
        param_sp             = 0;
        pbuf                 = param_stack;
        param_cap            = 256;
        fbuf                 = field_stack;
        field_cap            = 2048;
        deferred_arr         = def;
        deferred_structs     = dstr;
        deferred_struct_cnt  = dstr_cnt;
        max_deferred_structs = max_dstr;
        cur_tu_id            = tu_id;
        is_hdr_only          = 0;
    }
#endif
};

struct LocalVar {
    uint64_t name_hash;
    uint32_t name_off;
    uint32_t name_len;
    uint32_t type_id;
    int32_t  rbp_off;     // negative offset from rbp (or sym_id if is_static/is_enum/is_typedef)
    uint8_t  kind;        // 0=stack local, 1=static local (sym_id in rbp_off), 2=local typedef, 3=local enumval, 4=VLA ptr at [rbp+rbp_off]
    uint8_t  known_kind;  // 0=runtime, 1=known compile-time int (enum_val), 2=known global sym+off (known_sym_id, enum_val)
    int16_t  prev_local;  // previous local index in local_hash bucket (-1 = none)
    int32_t  known_sym_id;
    int64_t  enum_val;
};

struct LocalTypedefEntry {
    uint64_t hash;
    uint32_t off;
    uint32_t len;
    uint32_t type_id;
    uint8_t  const_mask = 0;
    uint8_t  pad[3] = {0, 0, 0};
};
