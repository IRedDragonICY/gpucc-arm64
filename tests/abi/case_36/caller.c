// FLAGS: -std=c2x
/* Curated System V AMD64 Cross-ABI Case 36 caller: C11/C23 _Atomic, bool, and nullptr_t */
#include "abi_common.h"

int g_abi_checks = 0;

_Atomic(bool)      g_caller_abool = true;
_Atomic(int32_t)   g_caller_ai32  = 1000;
_Atomic(uint64_t)  g_caller_au64  = 0x0100020003000400ULL;
_Atomic(AtomPair8) g_caller_apair8;

#define CHECK_EQ(label, expr, exp, fmt, cast_t) do { \
    g_abi_checks++; \
    if ((expr) != (exp)) { \
        fprintf(stderr, "ABI_FAIL case=36 side=caller param=%s expected=" fmt " actual=" fmt "\n", \
                (label), (cast_t)(exp), (cast_t)(expr)); \
        exit(1); \
    } \
} while (0)

int main(void) {
    atomic_init(&g_caller_apair8, ((AtomPair8){ .lo = 111, .hi = -222 }));
    abi_atomic_init_callee_globals();

    int sentinel_a = 42;
    int sentinel_b = 99;

    {
        bool rb = abi_bool_nullptr_spill(
            true, nullptr, &sentinel_a,
            false, true, false,
            true, nullptr, &sentinel_b, false
        );
        CHECK_EQ("ret_bool", (int)rb, 1, "%d", int);
    }

    {
        NullBoolEnvelope in_env = {
            .flag_a = true,
            .flag_b = false,
            .tag = -1357,
            .seq = 24681357,
            .np = nullptr,
            .vp = nullptr
        };
        NullBoolEnvelope out_env = in_env;
        nullptr_t rnp = abi_nullptr_envelope(in_env, &out_env, &sentinel_a);
        CHECK_EQ("rnp_is_null", (rnp == nullptr), 1, "%d", int);
        CHECK_EQ("out_env.flag_a", (int)out_env.flag_a, 0, "%d", int);
        CHECK_EQ("out_env.flag_b", (int)out_env.flag_b, 1, "%d", int);
        CHECK_EQ("out_env.tag", out_env.tag, 7531, "%d", int);
        CHECK_EQ("out_env.seq", out_env.seq, -97531, "%d", int);
        CHECK_EQ("out_env.np", (out_env.np == nullptr), 1, "%d", int);
        CHECK_EQ("out_env.vp", (out_env.vp == &sentinel_a), 1, "%d", int);
    }

    {
        _Atomic(int32_t)   loc_i32 = -500;
        _Atomic(uint64_t)  loc_u64 = 0x1020304050607080ULL;
        _Atomic(AtomPair8) loc_pair;
        atomic_init(&loc_pair, ((AtomPair8){ .lo = 300, .hi = 400 }));

        AtomPair8 prev = abi_atomic_cross_xchg(
            &loc_i32,
            &loc_u64,
            &loc_pair,
            (AtomPair8){ .lo = -900, .hi = 1800 }
        );
        CHECK_EQ("prev.lo", prev.lo, 300, "%d", int);
        CHECK_EQ("prev.hi", prev.hi, 400, "%d", int);

        AtomPair8 after_loc = atomic_load(&loc_pair);
        CHECK_EQ("after_loc.lo", after_loc.lo, -900, "%d", int);
        CHECK_EQ("after_loc.hi", after_loc.hi, 1800, "%d", int);
        CHECK_EQ("loc_i32", atomic_load(&loc_i32), -425, "%d", int);
        CHECK_EQ("loc_u64", atomic_load(&loc_u64), 0x10203040506070FFULL, "%llu", unsigned long long);

        /* Verify callee mutated caller's _Atomic globals AND caller sees callee's _Atomic globals */
        CHECK_EQ("g_caller_abool", (int)atomic_load(&g_caller_abool), 0, "%d", int);
        CHECK_EQ("g_caller_ai32", atomic_load(&g_caller_ai32), 1333, "%d", int);
        CHECK_EQ("g_caller_au64", atomic_load(&g_caller_au64), 0x0100020003000500ULL, "%llu", unsigned long long);
        AtomPair8 cp = atomic_load(&g_caller_apair8);
        CHECK_EQ("g_caller_apair8.lo", cp.lo, 777, "%d", int);
        CHECK_EQ("g_caller_apair8.hi", cp.hi, -888, "%d", int);

        CHECK_EQ("g_callee_abool", (int)atomic_load(&g_callee_abool), 1, "%d", int);
        CHECK_EQ("g_callee_ai32", atomic_load(&g_callee_ai32), -2042, "%d", int);
        CHECK_EQ("g_callee_au64", atomic_load(&g_callee_au64), 0xABCDEF0012345678ULL, "%llu", unsigned long long);
        AtomPair8 ep = atomic_load(&g_callee_apair8);
        CHECK_EQ("g_callee_apair8.lo", ep.lo, -1234, "%d", int);
        CHECK_EQ("g_callee_apair8.hi", ep.hi, 5678, "%d", int);
    }

    printf("ABI_OK case=36 checks=%d\n", g_abi_checks);
    return 0;
}
