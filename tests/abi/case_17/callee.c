/* Auto-generated ABI callee (seed=4001) */
#include "abi_common.h"

int64_t abi_deep_spill_all(int8_t g0, uint8_t g1, int16_t g2, uint16_t g3, int32_t g4, SSpillInt16 si_bound, uint32_t g5_in_r9, int64_t g6_stk, uint64_t g7_stk, _Bool g8_bool_stk, float x0, double x1, float x2, double x3, float x4, double x5, float x6, SSpillSse16 ss_bound, double x7_in_xmm7, float x8_stk, double x9_stk, SSpillMix16 sm_stk, int32_t g9_tail, double x10_tail) {
    g_abi_checks++;
    if ((g0) != ((int8_t)(-87))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=g0 expected=%d actual=%d\n", (int)((int8_t)(-87)), (int)(g0));
        exit(1);
    }
    g_abi_checks++;
    if ((g1) != ((uint8_t)(64U))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=g1 expected=%u actual=%u\n", (unsigned int)((uint8_t)(64U)), (unsigned int)(g1));
        exit(1);
    }
    g_abi_checks++;
    if ((g2) != ((int16_t)(-7406))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=g2 expected=%d actual=%d\n", (int)((int16_t)(-7406)), (int)(g2));
        exit(1);
    }
    g_abi_checks++;
    if ((g3) != ((uint16_t)(25318U))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=g3 expected=%u actual=%u\n", (unsigned int)((uint16_t)(25318U)), (unsigned int)(g3));
        exit(1);
    }
    g_abi_checks++;
    if ((g4) != ((int32_t)(514860300))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=g4 expected=%d actual=%d\n", (int)((int32_t)(514860300)), (int)(g4));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.a) != ((int64_t)(282880698207466270LL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=si_bound.a expected=%lld actual=%lld\n", (long long)((int64_t)(282880698207466270LL)), (long long)(si_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.b) != ((uint64_t)(327422569034723939ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=si_bound.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(327422569034723939ULL)), (unsigned long long)(si_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((g5_in_r9) != ((uint32_t)(2796883617U))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=g5_in_r9 expected=%u actual=%u\n", (unsigned int)((uint32_t)(2796883617U)), (unsigned int)(g5_in_r9));
        exit(1);
    }
    g_abi_checks++;
    if ((g6_stk) != ((int64_t)(-176245337131664072LL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=g6_stk expected=%lld actual=%lld\n", (long long)((int64_t)(-176245337131664072LL)), (long long)(g6_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g7_stk) != ((uint64_t)(113676488380442189ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=g7_stk expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(113676488380442189ULL)), (unsigned long long)(g7_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g8_bool_stk) != ((_Bool)0)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=g8_bool_stk expected=%d actual=%d\n", (int)((_Bool)0), (int)(g8_bool_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x0) != (-254.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=x0 expected=%.6f actual=%.6f\n", (double)(-254.625000f), (double)(x0));
        exit(1);
    }
    g_abi_checks++;
    if ((x1) != (44.25000000)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=x1 expected=%.8f actual=%.8f\n", (double)(44.25000000), (double)(x1));
        exit(1);
    }
    g_abi_checks++;
    if ((x2) != (13.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=x2 expected=%.6f actual=%.6f\n", (double)(13.187500f), (double)(x2));
        exit(1);
    }
    g_abi_checks++;
    if ((x3) != (43.89062500)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=x3 expected=%.8f actual=%.8f\n", (double)(43.89062500), (double)(x3));
        exit(1);
    }
    g_abi_checks++;
    if ((x4) != (230.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=x4 expected=%.6f actual=%.6f\n", (double)(230.437500f), (double)(x4));
        exit(1);
    }
    g_abi_checks++;
    if ((x5) != (991.64062500)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=x5 expected=%.8f actual=%.8f\n", (double)(991.64062500), (double)(x5));
        exit(1);
    }
    g_abi_checks++;
    if ((x6) != (159.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=x6 expected=%.6f actual=%.6f\n", (double)(159.937500f), (double)(x6));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.a) != (-31.96875000)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=ss_bound.a expected=%.8f actual=%.8f\n", (double)(-31.96875000), (double)(ss_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.b) != (338.09375000)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=ss_bound.b expected=%.8f actual=%.8f\n", (double)(338.09375000), (double)(ss_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((x7_in_xmm7) != (953.84375000)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=x7_in_xmm7 expected=%.8f actual=%.8f\n", (double)(953.84375000), (double)(x7_in_xmm7));
        exit(1);
    }
    g_abi_checks++;
    if ((x8_stk) != (-255.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=x8_stk expected=%.6f actual=%.6f\n", (double)(-255.687500f), (double)(x8_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x9_stk) != (572.53125000)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=x9_stk expected=%.8f actual=%.8f\n", (double)(572.53125000), (double)(x9_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.a) != (-167.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=sm_stk.a expected=%.6f actual=%.6f\n", (double)(-167.500000f), (double)(sm_stk.a));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.b) != (-190.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=sm_stk.b expected=%.6f actual=%.6f\n", (double)(-190.437500f), (double)(sm_stk.b));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.q) != ((int64_t)(-210112848387037714LL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=sm_stk.q expected=%lld actual=%lld\n", (long long)((int64_t)(-210112848387037714LL)), (long long)(sm_stk.q));
        exit(1);
    }
    g_abi_checks++;
    if ((g9_tail) != ((int32_t)(347348517))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=g9_tail expected=%d actual=%d\n", (int)((int32_t)(347348517)), (int)(g9_tail));
        exit(1);
    }
    g_abi_checks++;
    if ((x10_tail) != (-155.23437500)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=callee param=x10_tail expected=%.8f actual=%.8f\n", (double)(-155.23437500), (double)(x10_tail));
        exit(1);
    }
    return (int64_t)(-23964455635422559LL);
}

double abi_deep_spill_rand(uint8_t p0, uint32_t p1, uint8_t p2, int32_t p3, SSpillInt16 p4, int32_t p5, int16_t p6, uint64_t p7, _Bool p8, int32_t p9, double p10, SSpillInt16 p11, float p12, _Bool p13, int8_t p14, uint16_t p15, SSpillMix16 p16, int8_t p17) {
    g_abi_checks++;
    if ((p0) != ((uint8_t)(85U))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p0 expected=%u actual=%u\n", (unsigned int)((uint8_t)(85U)), (unsigned int)(p0));
        exit(1);
    }
    g_abi_checks++;
    if ((p1) != ((uint32_t)(2747115800U))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p1 expected=%u actual=%u\n", (unsigned int)((uint32_t)(2747115800U)), (unsigned int)(p1));
        exit(1);
    }
    g_abi_checks++;
    if ((p2) != ((uint8_t)(72U))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p2 expected=%u actual=%u\n", (unsigned int)((uint8_t)(72U)), (unsigned int)(p2));
        exit(1);
    }
    g_abi_checks++;
    if ((p3) != ((int32_t)(-124654251))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p3 expected=%d actual=%d\n", (int)((int32_t)(-124654251)), (int)(p3));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.a) != ((int64_t)(-199175139888903205LL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p4.a expected=%lld actual=%lld\n", (long long)((int64_t)(-199175139888903205LL)), (long long)(p4.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.b) != ((uint64_t)(172769703911203166ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p4.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(172769703911203166ULL)), (unsigned long long)(p4.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p5) != ((int32_t)(-979682150))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p5 expected=%d actual=%d\n", (int)((int32_t)(-979682150)), (int)(p5));
        exit(1);
    }
    g_abi_checks++;
    if ((p6) != ((int16_t)(19423))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p6 expected=%d actual=%d\n", (int)((int16_t)(19423)), (int)(p6));
        exit(1);
    }
    g_abi_checks++;
    if ((p7) != ((uint64_t)(708348427220601024ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p7 expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(708348427220601024ULL)), (unsigned long long)(p7));
        exit(1);
    }
    g_abi_checks++;
    if ((p8) != ((_Bool)1)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p8 expected=%d actual=%d\n", (int)((_Bool)1), (int)(p8));
        exit(1);
    }
    g_abi_checks++;
    if ((p9) != ((int32_t)(107283872))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p9 expected=%d actual=%d\n", (int)((int32_t)(107283872)), (int)(p9));
        exit(1);
    }
    g_abi_checks++;
    if ((p10) != (-154.73437500)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p10 expected=%.8f actual=%.8f\n", (double)(-154.73437500), (double)(p10));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.a) != ((int64_t)(-173785907090592156LL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p11.a expected=%lld actual=%lld\n", (long long)((int64_t)(-173785907090592156LL)), (long long)(p11.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.b) != ((uint64_t)(11585135280851758ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p11.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(11585135280851758ULL)), (unsigned long long)(p11.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p12) != (-214.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p12 expected=%.6f actual=%.6f\n", (double)(-214.125000f), (double)(p12));
        exit(1);
    }
    g_abi_checks++;
    if ((p13) != ((_Bool)0)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p13 expected=%d actual=%d\n", (int)((_Bool)0), (int)(p13));
        exit(1);
    }
    g_abi_checks++;
    if ((p14) != ((int8_t)(19))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p14 expected=%d actual=%d\n", (int)((int8_t)(19)), (int)(p14));
        exit(1);
    }
    g_abi_checks++;
    if ((p15) != ((uint16_t)(25219U))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p15 expected=%u actual=%u\n", (unsigned int)((uint16_t)(25219U)), (unsigned int)(p15));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.a) != (9.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p16.a expected=%.6f actual=%.6f\n", (double)(9.687500f), (double)(p16.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.b) != (-52.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p16.b expected=%.6f actual=%.6f\n", (double)(-52.812500f), (double)(p16.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.q) != ((int64_t)(270989207392249179LL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p16.q expected=%lld actual=%lld\n", (long long)((int64_t)(270989207392249179LL)), (long long)(p16.q));
        exit(1);
    }
    g_abi_checks++;
    if ((p17) != ((int8_t)(-90))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=callee param=p17 expected=%d actual=%d\n", (int)((int8_t)(-90)), (int)(p17));
        exit(1);
    }
    return -402.60937500;
}

