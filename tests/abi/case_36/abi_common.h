// FLAGS: -std=c2x
/* Curated System V AMD64 Cross-ABI Case 36: C11/C23 _Atomic Scalars/8B-Struct, bool, and nullptr_t */
#ifndef ABI_COMMON_H
#define ABI_COMMON_H

#include <stdatomic.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

extern int g_abi_checks;

typedef struct AtomPair8_s {
    int32_t lo;
    int32_t hi;
} AtomPair8;

typedef struct NullBoolEnvelope_s {
    bool      flag_a;
    bool      flag_b;
    int16_t   tag;
    int32_t   seq;
    nullptr_t np;
    void     *vp;
} NullBoolEnvelope;

static_assert(sizeof(AtomPair8) == 8 && alignof(AtomPair8) == 4);
static_assert(sizeof(_Atomic(AtomPair8)) == 8 && alignof(_Atomic(AtomPair8)) == 8);
static_assert(sizeof(nullptr_t) == 8 && alignof(nullptr_t) == 8);
static_assert(sizeof(NullBoolEnvelope) == 24);

/* Cross-TU shared _Atomic globals (defined in caller.c and callee.c) */
extern _Atomic(bool)      g_caller_abool;
extern _Atomic(int32_t)   g_caller_ai32;
extern _Atomic(uint64_t)  g_caller_au64;
extern _Atomic(AtomPair8) g_caller_apair8;

extern _Atomic(bool)      g_callee_abool;
extern _Atomic(int32_t)   g_callee_ai32;
extern _Atomic(uint64_t)  g_callee_au64;
extern _Atomic(AtomPair8) g_callee_apair8;

void abi_atomic_init_callee_globals(void);

bool abi_bool_nullptr_spill(
    bool b0, nullptr_t n0, void *vp0,
    bool b1, bool b2, bool b3,
    bool stk_b4, nullptr_t stk_n1, void *stk_vp1, bool stk_b5
);

nullptr_t abi_nullptr_envelope(
    NullBoolEnvelope env_in,
    NullBoolEnvelope *env_out,
    void *non_null_sentinel
);

AtomPair8 abi_atomic_cross_xchg(
    _Atomic(int32_t)   *p_i32,
    _Atomic(uint64_t)  *p_u64,
    _Atomic(AtomPair8) *p_pair,
    AtomPair8           desired_pair
);

#endif /* ABI_COMMON_H */
