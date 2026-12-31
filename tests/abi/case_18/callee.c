/* Auto-generated ABI callee (seed=4002) */
#include "abi_common.h"

int64_t abi_deep_spill_all(int8_t g0, uint8_t g1, int16_t g2, uint16_t g3, int32_t g4, SSpillInt16 si_bound, uint32_t g5_in_r9, int64_t g6_stk, uint64_t g7_stk, _Bool g8_bool_stk, float x0, double x1, float x2, double x3, float x4, double x5, float x6, SSpillSse16 ss_bound, double x7_in_xmm7, float x8_stk, double x9_stk, SSpillMix16 sm_stk, int32_t g9_tail, double x10_tail) {
    g_abi_checks++;
    if ((g0) != ((int8_t)(52))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=g0 expected=%d actual=%d\n", (int)((int8_t)(52)), (int)(g0));
        exit(1);
    }
    g_abi_checks++;
    if ((g1) != ((uint8_t)(77U))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=g1 expected=%u actual=%u\n", (unsigned int)((uint8_t)(77U)), (unsigned int)(g1));
        exit(1);
    }
    g_abi_checks++;
    if ((g2) != ((int16_t)(-24981))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=g2 expected=%d actual=%d\n", (int)((int16_t)(-24981)), (int)(g2));
        exit(1);
    }
    g_abi_checks++;
    if ((g3) != ((uint16_t)(23067U))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=g3 expected=%u actual=%u\n", (unsigned int)((uint16_t)(23067U)), (unsigned int)(g3));
        exit(1);
    }
    g_abi_checks++;
    if ((g4) != ((int32_t)(-757841814))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=g4 expected=%d actual=%d\n", (int)((int32_t)(-757841814)), (int)(g4));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.a) != ((int64_t)(-120262356591406322LL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=si_bound.a expected=%lld actual=%lld\n", (long long)((int64_t)(-120262356591406322LL)), (long long)(si_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.b) != ((uint64_t)(210795500403402566ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=si_bound.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(210795500403402566ULL)), (unsigned long long)(si_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((g5_in_r9) != ((uint32_t)(3974619666U))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=g5_in_r9 expected=%u actual=%u\n", (unsigned int)((uint32_t)(3974619666U)), (unsigned int)(g5_in_r9));
        exit(1);
    }
    g_abi_checks++;
    if ((g6_stk) != ((int64_t)(-199071182145495497LL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=g6_stk expected=%lld actual=%lld\n", (long long)((int64_t)(-199071182145495497LL)), (long long)(g6_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g7_stk) != ((uint64_t)(149977431738719465ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=g7_stk expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(149977431738719465ULL)), (unsigned long long)(g7_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g8_bool_stk) != ((_Bool)0)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=g8_bool_stk expected=%d actual=%d\n", (int)((_Bool)0), (int)(g8_bool_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x0) != (30.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=x0 expected=%.6f actual=%.6f\n", (double)(30.500000f), (double)(x0));
        exit(1);
    }
    g_abi_checks++;
    if ((x1) != (-882.54687500)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=x1 expected=%.8f actual=%.8f\n", (double)(-882.54687500), (double)(x1));
        exit(1);
    }
    g_abi_checks++;
    if ((x2) != (-135.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=x2 expected=%.6f actual=%.6f\n", (double)(-135.250000f), (double)(x2));
        exit(1);
    }
    g_abi_checks++;
    if ((x3) != (-962.87500000)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=x3 expected=%.8f actual=%.8f\n", (double)(-962.87500000), (double)(x3));
        exit(1);
    }
    g_abi_checks++;
    if ((x4) != (-171.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=x4 expected=%.6f actual=%.6f\n", (double)(-171.812500f), (double)(x4));
        exit(1);
    }
    g_abi_checks++;
    if ((x5) != (37.25000000)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=x5 expected=%.8f actual=%.8f\n", (double)(37.25000000), (double)(x5));
        exit(1);
    }
    g_abi_checks++;
    if ((x6) != (-33.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=x6 expected=%.6f actual=%.6f\n", (double)(-33.937500f), (double)(x6));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.a) != (-560.84375000)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=ss_bound.a expected=%.8f actual=%.8f\n", (double)(-560.84375000), (double)(ss_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.b) != (-372.37500000)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=ss_bound.b expected=%.8f actual=%.8f\n", (double)(-372.37500000), (double)(ss_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((x7_in_xmm7) != (-254.45312500)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=x7_in_xmm7 expected=%.8f actual=%.8f\n", (double)(-254.45312500), (double)(x7_in_xmm7));
        exit(1);
    }
    g_abi_checks++;
    if ((x8_stk) != (122.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=x8_stk expected=%.6f actual=%.6f\n", (double)(122.437500f), (double)(x8_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x9_stk) != (-356.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=x9_stk expected=%.8f actual=%.8f\n", (double)(-356.18750000), (double)(x9_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.d) != (39.56250000)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=sm_stk.d expected=%.8f actual=%.8f\n", (double)(39.56250000), (double)(sm_stk.d));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.c) != ((int8_t)(29))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=sm_stk.c expected=%d actual=%d\n", (int)((int8_t)(29)), (int)(sm_stk.c));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.s) != ((int16_t)(-29106))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=sm_stk.s expected=%d actual=%d\n", (int)((int16_t)(-29106)), (int)(sm_stk.s));
        exit(1);
    }
    g_abi_checks++;
    if ((g9_tail) != ((int32_t)(9810102))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=g9_tail expected=%d actual=%d\n", (int)((int32_t)(9810102)), (int)(g9_tail));
        exit(1);
    }
    g_abi_checks++;
    if ((x10_tail) != (-305.29687500)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=callee param=x10_tail expected=%.8f actual=%.8f\n", (double)(-305.29687500), (double)(x10_tail));
        exit(1);
    }
    return (int64_t)(132568603146917117LL);
}

double abi_deep_spill_rand(_Bool p0, uint16_t p1, int64_t p2, int64_t p3, SSpillInt16 p4, double p5, int32_t p6, int32_t p7, uint64_t p8, uint16_t p9, uint64_t p10, SSpillMix16 p11, int64_t p12, uint32_t p13, int16_t p14, int32_t p15, SSpillMix16 p16, int64_t p17) {
    g_abi_checks++;
    if ((p0) != ((_Bool)0)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p0 expected=%d actual=%d\n", (int)((_Bool)0), (int)(p0));
        exit(1);
    }
    g_abi_checks++;
    if ((p1) != ((uint16_t)(44366U))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p1 expected=%u actual=%u\n", (unsigned int)((uint16_t)(44366U)), (unsigned int)(p1));
        exit(1);
    }
    g_abi_checks++;
    if ((p2) != ((int64_t)(-90067179113168053LL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p2 expected=%lld actual=%lld\n", (long long)((int64_t)(-90067179113168053LL)), (long long)(p2));
        exit(1);
    }
    g_abi_checks++;
    if ((p3) != ((int64_t)(112580827619305543LL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p3 expected=%lld actual=%lld\n", (long long)((int64_t)(112580827619305543LL)), (long long)(p3));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.a) != ((int64_t)(-270935604048184426LL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p4.a expected=%lld actual=%lld\n", (long long)((int64_t)(-270935604048184426LL)), (long long)(p4.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.b) != ((uint64_t)(1039395480850305194ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p4.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(1039395480850305194ULL)), (unsigned long long)(p4.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p5) != (664.10937500)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p5 expected=%.8f actual=%.8f\n", (double)(664.10937500), (double)(p5));
        exit(1);
    }
    g_abi_checks++;
    if ((p6) != ((int32_t)(-421879999))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p6 expected=%d actual=%d\n", (int)((int32_t)(-421879999)), (int)(p6));
        exit(1);
    }
    g_abi_checks++;
    if ((p7) != ((int32_t)(794410762))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p7 expected=%d actual=%d\n", (int)((int32_t)(794410762)), (int)(p7));
        exit(1);
    }
    g_abi_checks++;
    if ((p8) != ((uint64_t)(371334244430210023ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p8 expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(371334244430210023ULL)), (unsigned long long)(p8));
        exit(1);
    }
    g_abi_checks++;
    if ((p9) != ((uint16_t)(42435U))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p9 expected=%u actual=%u\n", (unsigned int)((uint16_t)(42435U)), (unsigned int)(p9));
        exit(1);
    }
    g_abi_checks++;
    if ((p10) != ((uint64_t)(1106772215693613610ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p10 expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(1106772215693613610ULL)), (unsigned long long)(p10));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.d) != (-1001.96875000)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p11.d expected=%.8f actual=%.8f\n", (double)(-1001.96875000), (double)(p11.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.c) != ((int8_t)(64))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p11.c expected=%d actual=%d\n", (int)((int8_t)(64)), (int)(p11.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.s) != ((int16_t)(-29129))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p11.s expected=%d actual=%d\n", (int)((int16_t)(-29129)), (int)(p11.s));
        exit(1);
    }
    g_abi_checks++;
    if ((p12) != ((int64_t)(113586796334600689LL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p12 expected=%lld actual=%lld\n", (long long)((int64_t)(113586796334600689LL)), (long long)(p12));
        exit(1);
    }
    g_abi_checks++;
    if ((p13) != ((uint32_t)(2377905783U))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p13 expected=%u actual=%u\n", (unsigned int)((uint32_t)(2377905783U)), (unsigned int)(p13));
        exit(1);
    }
    g_abi_checks++;
    if ((p14) != ((int16_t)(-26904))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p14 expected=%d actual=%d\n", (int)((int16_t)(-26904)), (int)(p14));
        exit(1);
    }
    g_abi_checks++;
    if ((p15) != ((int32_t)(304782357))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p15 expected=%d actual=%d\n", (int)((int32_t)(304782357)), (int)(p15));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.d) != (324.98437500)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p16.d expected=%.8f actual=%.8f\n", (double)(324.98437500), (double)(p16.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.c) != ((int8_t)(67))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p16.c expected=%d actual=%d\n", (int)((int8_t)(67)), (int)(p16.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.s) != ((int16_t)(-25514))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p16.s expected=%d actual=%d\n", (int)((int16_t)(-25514)), (int)(p16.s));
        exit(1);
    }
    g_abi_checks++;
    if ((p17) != ((int64_t)(-125559970131642549LL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=callee param=p17 expected=%lld actual=%lld\n", (long long)((int64_t)(-125559970131642549LL)), (long long)(p17));
        exit(1);
    }
    return 1016.56250000;
}

