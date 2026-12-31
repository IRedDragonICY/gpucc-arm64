// FLAGS: -std=c2x
/* Curated System V AMD64 Cross-ABI Case 36 callee: C11/C23 _Atomic, bool, and nullptr_t */
#include "abi_common.h"

_Atomic(bool)      g_callee_abool = false;
_Atomic(int32_t)   g_callee_ai32  = -2000;
_Atomic(uint64_t)  g_callee_au64  = 0xABCDEF0000000000ULL;
_Atomic(AtomPair8) g_callee_apair8;

#define CHECK_EQ(label, expr, exp, fmt, cast_t) do { \
    g_abi_checks++; \
    if ((expr) != (exp)) { \
        fprintf(stderr, "ABI_FAIL case=36 side=callee param=%s expected=" fmt " actual=" fmt "\n", \
                (label), (cast_t)(exp), (cast_t)(expr)); \
        exit(1); \
    } \
} while (0)

void abi_atomic_init_callee_globals(void) {
    atomic_init(&g_callee_apair8, ((AtomPair8){ .lo = -10, .hi = 20 }));
}

bool abi_bool_nullptr_spill(
    bool b0, nullptr_t n0, void *vp0,
    bool b1, bool b2, bool b3,
    bool stk_b4, nullptr_t stk_n1, void *stk_vp1, bool stk_b5
) {
    CHECK_EQ("b0", (int)b0, 1, "%d", int);
    CHECK_EQ("n0_is_null", (n0 == nullptr), 1, "%d", int);
    CHECK_EQ("vp0_nonnull", (vp0 != nullptr && *(int *)vp0 == 42), 1, "%d", int);
    CHECK_EQ("b1", (int)b1, 0, "%d", int);
    CHECK_EQ("b2", (int)b2, 1, "%d", int);
    CHECK_EQ("b3", (int)b3, 0, "%d", int);
    CHECK_EQ("stk_b4", (int)stk_b4, 1, "%d", int);
    CHECK_EQ("stk_n1_is_null", (stk_n1 == nullptr), 1, "%d", int);
    CHECK_EQ("stk_vp1_nonnull", (stk_vp1 != nullptr && *(int *)stk_vp1 == 99), 1, "%d", int);
    CHECK_EQ("stk_b5", (int)stk_b5, 0, "%d", int);
    return (b0 && !b1 && b2 && !b3 && stk_b4 && !stk_b5);
}

nullptr_t abi_nullptr_envelope(
    NullBoolEnvelope env_in,
    NullBoolEnvelope *env_out,
    void *non_null_sentinel
) {
    CHECK_EQ("env_in.flag_a", (int)env_in.flag_a, 1, "%d", int);
    CHECK_EQ("env_in.flag_b", (int)env_in.flag_b, 0, "%d", int);
    CHECK_EQ("env_in.tag", env_in.tag, -1357, "%d", int);
    CHECK_EQ("env_in.seq", env_in.seq, 24681357, "%d", int);
    CHECK_EQ("env_in.np", (env_in.np == nullptr), 1, "%d", int);
    CHECK_EQ("env_in.vp", (env_in.vp == nullptr), 1, "%d", int);
    CHECK_EQ("sentinel_ok", (non_null_sentinel != nullptr), 1, "%d", int);

    env_out->flag_a = false;
    env_out->flag_b = true;
    env_out->tag = 7531;
    env_out->seq = -97531;
    env_out->np = nullptr;
    env_out->vp = non_null_sentinel;
    return nullptr;
}

AtomPair8 abi_atomic_cross_xchg(
    _Atomic(int32_t)   *p_i32,
    _Atomic(uint64_t)  *p_u64,
    _Atomic(AtomPair8) *p_pair,
    AtomPair8           desired_pair
) {
    int32_t old_i32 = atomic_fetch_add(p_i32, 75);
    CHECK_EQ("old_i32", old_i32, -500, "%d", int);

    uint64_t old_u64 = atomic_fetch_or(p_u64, 0xFFULL);
    CHECK_EQ("old_u64", old_u64, 0x1020304050607080ULL, "%llu", unsigned long long);

    AtomPair8 cur_pair = atomic_load(p_pair);
    CHECK_EQ("cur_pair.lo", cur_pair.lo, 300, "%d", int);
    CHECK_EQ("cur_pair.hi", cur_pair.hi, 400, "%d", int);
    AtomPair8 prev_pair = atomic_exchange(p_pair, desired_pair);

    /* Mutate caller's _Atomic globals across ABI via RMW / CAS / exchange */
    bool exp_b = true;
    bool cas_b = atomic_compare_exchange_strong(&g_caller_abool, &exp_b, false);
    CHECK_EQ("cas_caller_abool", (int)cas_b, 1, "%d", int);
    atomic_fetch_add(&g_caller_ai32, 333);
    atomic_fetch_add(&g_caller_au64, 0x100ULL);

    AtomPair8 exp_cp = { .lo = 111, .hi = -222 };
    bool cas_cp = atomic_compare_exchange_strong(
        &g_caller_apair8, &exp_cp, ((AtomPair8){ .lo = 777, .hi = -888 })
    );
    CHECK_EQ("cas_caller_apair8", (int)cas_cp, 1, "%d", int);

    /* Update callee's _Atomic globals for caller to inspect */
    atomic_store(&g_callee_abool, true);
    atomic_fetch_sub(&g_callee_ai32, 42);
    atomic_fetch_or(&g_callee_au64, 0x12345678ULL);
    atomic_store(&g_callee_apair8, ((AtomPair8){ .lo = -1234, .hi = 5678 }));

    return prev_pair;
}
