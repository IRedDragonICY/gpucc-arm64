#pragma once
#include "backend/decl/decl_types.hpp"
#include <cstdint>

static constexpr uint32_t FC_MAX_LOCALS   = 2048;
static constexpr uint32_t FC_MAX_SCOPES   = 64;
static constexpr uint32_t FC_MAX_BREAKS   = 1024;
static constexpr uint32_t FC_MAX_CONTS    = 512;
static constexpr uint32_t FC_MAX_CASES    = 1024;
static constexpr uint32_t FC_MAX_SWITCHES = 32;
static constexpr uint32_t FC_MAX_LOOPS    = 64;
static constexpr uint32_t FC_MAX_LABELS   = 512;
static constexpr uint32_t FC_MAX_GOTOS    = 1024;
static constexpr uint32_t FC_MAX_RETS     = 512;

struct SwitchCaseRec {
    int64_t  val;
    uint32_t target_pos;
    uint8_t  is_default;
};

struct SwitchFrame {
    uint32_t dispatch_jmp;
    uint32_t case_start;
    uint32_t case_count;
    int32_t  default_pos;
    uint32_t break_start;
    uint32_t expr_tid;
    int32_t  expr_slot;
};

struct LoopFrame {
    uint32_t break_start;
    uint32_t cont_start;
    bool     is_switch;
    uint32_t local_base;
};

struct LabelRec {
    uint64_t hash;
    uint32_t off;
    uint32_t len;
    uint32_t code_pos;
    uint32_t inline_id;
};

struct GotoPatch {
    uint64_t hash;
    uint32_t off;
    uint32_t len;
    uint32_t jmp_disp_at;
    uint32_t inline_id;
};

struct FuncProf {
    uint64_t clk_const;
    uint64_t clk_inval;
    uint64_t clk_inline;
    uint64_t clk_asm;
    uint64_t clk_assign_rw;
    uint64_t clk_decl;
    uint64_t clk_sym;
    uint64_t clk_type_probe;
    uint32_t cnt_const;
    uint32_t cnt_inval;
    uint32_t toks_inval;
    uint32_t cnt_inl1;
    uint32_t cnt_inl4;
    uint32_t toks_inl;
    uint32_t cnt_asm;
    uint32_t cnt_assign_rw;
    uint32_t cnt_decl;
    uint32_t cnt_sym;
    uint32_t cnt_type_probe;
    uint32_t in_const_depth;
};

struct ConstMemoEntry {
    uint32_t s;
    uint32_t e;
    uint32_t epoch;
    uint8_t  status;
    uint8_t  is_bool_expr;
    uint16_t pad;
    int64_t  val;
};

struct FieldCacheEntry {
    uint32_t agg_tid;
    uint32_t name_len;
    uint32_t extra_off;
    uint32_t pad;
    uint64_t name_hash;
    FieldRec field;
};

struct SymCacheEntry {
    uint64_t name_hash;
    uint32_t name_len;
    int32_t  sid;
    uint32_t epoch;
    uint32_t pad;
};

struct FuncScratch {
    // Hot per-function prefix (~6 KB contiguous -> L1D/L2 resident for 99% of functions!)
    int16_t           local_hash[256];
    uint32_t          scope_base[FC_MAX_SCOPES];
    uint32_t          ltypedef_base[FC_MAX_SCOPES];
    int32_t           scope_frame_base[FC_MAX_SCOPES];
    uint32_t          scope_label_base[FC_MAX_SCOPES];
    uint16_t          const_local_list[64];
    uint32_t          if_jmp_sp;
    uint32_t          memo_epoch;
    uint32_t          cache_epoch;
    FieldCacheEntry   field_cache[64];
    SymCacheEntry     sym_cache[64];
    LocalVar          locals[FC_MAX_LOCALS];
    // Cold / large-function-only arrays
    LocalTypedefEntry ltypedefs[128];
    uint32_t          break_patches[FC_MAX_BREAKS];
    uint32_t          cont_patches[FC_MAX_CONTS];
    SwitchCaseRec     cases[FC_MAX_CASES];
    SwitchFrame       switches[FC_MAX_SWITCHES];
    LoopFrame         loops[FC_MAX_LOOPS];
    LabelRec          labels[FC_MAX_LABELS];
    GotoPatch         gotos[FC_MAX_GOTOS];
    uint32_t          ret_patches[FC_MAX_RETS];
    uint32_t          if_end_jmps[512];
    ConstMemoEntry    const_memo[256];
    char              asm_tpl[4096];
    char              asm_inst[8192];
    DeclScratch       dscr;
    FuncProf          prof_buf;
};

// Expression result metadata
struct ExprVal {
    uint32_t type_id;
    bool     is_lval;
    uint8_t  bit_off;
    uint8_t  bit_width;
    uint8_t  addr_space; // 0=normal, 1=__seg_gs, 2=__seg_fs
};

static constexpr uint32_t PAR_MAX_FUNCS           = 256;
static constexpr uint32_t PAR_MAX_CHUNKS_PER_FUNC = 32;
static constexpr uint32_t PAR_MIN_FUNC_TOKS       = 1000;
static constexpr uint32_t PAR_MIN_REGION_TOKS     = 650;
static constexpr uint32_t PAR_TARGET_CHUNK_TOKS   = 600;
static constexpr uint32_t DEF_STATIC_CAP          = 256;
static constexpr uint32_t SOLO_MAX_ITEMS          = PAR_MAX_FUNCS;

struct DeferredLocalStaticInit {
    uint32_t tu_id;
    uint32_t doff;
    uint32_t decl_tid;
    uint32_t brace_pos;
    uint32_t rb_pos;
    uint32_t arr_len;
    uint8_t  in_pch;
    uint8_t  ssec;
    uint16_t pad;
};

enum ParSplitMode : uint8_t {
    PAR_NONE    = 0,
    PAR_SWITCH  = 1,
    PAR_IFCHAIN = 2,
    PAR_SEQ     = 3,
};

struct ParChunkResult {
    uint32_t par_fid;
    uint32_t chunk_idx;
    uint32_t tok_start;
    uint32_t tok_end;
    uint32_t ir_off;
    uint32_t ir_len;
    int32_t  frame_used;
    int32_t  default_pos;
    uint32_t num_cases;
    uint32_t num_breaks;
    uint32_t num_exits;
    uint32_t num_conts;
    uint32_t num_rets;
    uint32_t num_labels;
    uint32_t num_gotos;
    uint32_t abort_flag;
    int32_t  err_code;
    uint32_t ended_dead;

    SwitchCaseRec cases[256];
    uint32_t      break_patches[256];
    uint32_t      exit_patches[128];
    uint32_t      cont_patches[128];
    uint32_t      ret_patches[128];
    LabelRec      labels[128];
    GotoPatch     gotos[256];
};

struct ParFuncDesc {
    uint32_t jid;
    uint8_t  mode;
    uint8_t  has_outer_loop;
    uint8_t  has_const_local;
    uint8_t  pad0;
    uint32_t split_lbrace;
    uint32_t split_rbrace;
    uint32_t seq_start_tok;
    uint32_t seq_end_tok;
    uint32_t num_chunks;
    uint32_t chunk_base;
    uint32_t chunk_start[PAR_MAX_CHUNKS_PER_FUNC];
    uint32_t chunk_end[PAR_MAX_CHUNKS_PER_FUNC];

    // Filled by Skeleton Pass:
    uint32_t skel_ok;
    uint32_t skel_ir_off;
    uint32_t skel_ir_len;
    uint32_t hole_ir_pos;
    uint32_t suffix_skel_pos;
    uint32_t frame_imm_at;
    uint32_t sw_j_disp;
    int32_t  sw_expr_slot;
    uint32_t sw_expr_tid;
    int32_t  skel_frame_used;
    uint32_t skel_epi_pos;
    uint32_t skel_cont_pos;
    uint32_t skel_brk_pos;
    uint32_t skel_num_labels;
    uint32_t skel_num_gotos;
    uint32_t ret_tid;
    int32_t  sret_rbp_off;
    int32_t  rsa_rbp_off;
    uint32_t va_gp_start;
    uint32_t va_fp_start;
    int32_t  va_overflow_off;
    uint32_t snap_num_locals;
    uint32_t snap_num_ltypedefs;
    uint32_t snap_scope_depth;
    uint32_t snap_num_const_locals;
    int32_t  snap_branch_depth;

    LocalVar          snap_locals[FC_MAX_LOCALS];
    int16_t           snap_local_hash[256];
    LocalTypedefEntry snap_ltypedefs[128];
    uint32_t          snap_scope_base[FC_MAX_SCOPES];
    uint32_t          snap_ltypedef_base[FC_MAX_SCOPES];
    uint16_t          snap_const_local_list[64];
    LabelRec          skel_labels[FC_MAX_LABELS];
    GotoPatch         skel_gotos[FC_MAX_GOTOS];
};

struct ParseTraceRec {
    uint32_t max_kclk;
    uint32_t tu_id;
    uint32_t sym_id;
    uint32_t tok_len;
    uint32_t ir_len;
    uint32_t pad;
    FuncProf prof;
};
