/* Auto-generated ABI callee (seed=4005) */
#include "abi_common.h"

int64_t abi_deep_spill_all(int8_t g0, uint8_t g1, int16_t g2, uint16_t g3, int32_t g4, SSpillInt16 si_bound, uint32_t g5_in_r9, int64_t g6_stk, uint64_t g7_stk, _Bool g8_bool_stk, float x0, double x1, float x2, double x3, float x4, double x5, float x6, SSpillSse16 ss_bound, double x7_in_xmm7, float x8_stk, double x9_stk, SSpillMix16 sm_stk, int32_t g9_tail, double x10_tail) {
    g_abi_checks++;
    if ((g0) != ((int8_t)(58))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=g0 expected=%d actual=%d\n", (int)((int8_t)(58)), (int)(g0));
        exit(1);
    }
    g_abi_checks++;
    if ((g1) != ((uint8_t)(68U))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=g1 expected=%u actual=%u\n", (unsigned int)((uint8_t)(68U)), (unsigned int)(g1));
        exit(1);
    }
    g_abi_checks++;
    if ((g2) != ((int16_t)(2073))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=g2 expected=%d actual=%d\n", (int)((int16_t)(2073)), (int)(g2));
        exit(1);
    }
    g_abi_checks++;
    if ((g3) != ((uint16_t)(10943U))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=g3 expected=%u actual=%u\n", (unsigned int)((uint16_t)(10943U)), (unsigned int)(g3));
        exit(1);
    }
    g_abi_checks++;
    if ((g4) != ((int32_t)(-873576357))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=g4 expected=%d actual=%d\n", (int)((int32_t)(-873576357)), (int)(g4));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.a) != ((int64_t)(-269226590518907453LL))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=si_bound.a expected=%lld actual=%lld\n", (long long)((int64_t)(-269226590518907453LL)), (long long)(si_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.b) != ((uint64_t)(464810479850629727ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=si_bound.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(464810479850629727ULL)), (unsigned long long)(si_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((g5_in_r9) != ((uint32_t)(726180460U))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=g5_in_r9 expected=%u actual=%u\n", (unsigned int)((uint32_t)(726180460U)), (unsigned int)(g5_in_r9));
        exit(1);
    }
    g_abi_checks++;
    if ((g6_stk) != ((int64_t)(-30331918934603364LL))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=g6_stk expected=%lld actual=%lld\n", (long long)((int64_t)(-30331918934603364LL)), (long long)(g6_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g7_stk) != ((uint64_t)(167377791999267519ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=g7_stk expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(167377791999267519ULL)), (unsigned long long)(g7_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g8_bool_stk) != ((_Bool)0)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=g8_bool_stk expected=%d actual=%d\n", (int)((_Bool)0), (int)(g8_bool_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x0) != (116.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=x0 expected=%.6f actual=%.6f\n", (double)(116.750000f), (double)(x0));
        exit(1);
    }
    g_abi_checks++;
    if ((x1) != (506.90625000)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=x1 expected=%.8f actual=%.8f\n", (double)(506.90625000), (double)(x1));
        exit(1);
    }
    g_abi_checks++;
    if ((x2) != (45.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=x2 expected=%.6f actual=%.6f\n", (double)(45.375000f), (double)(x2));
        exit(1);
    }
    g_abi_checks++;
    if ((x3) != (295.79687500)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=x3 expected=%.8f actual=%.8f\n", (double)(295.79687500), (double)(x3));
        exit(1);
    }
    g_abi_checks++;
    if ((x4) != (-27.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=x4 expected=%.6f actual=%.6f\n", (double)(-27.812500f), (double)(x4));
        exit(1);
    }
    g_abi_checks++;
    if ((x5) != (236.48437500)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=x5 expected=%.8f actual=%.8f\n", (double)(236.48437500), (double)(x5));
        exit(1);
    }
    g_abi_checks++;
    if ((x6) != (36.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=x6 expected=%.6f actual=%.6f\n", (double)(36.312500f), (double)(x6));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.a) != (547.28125000)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=ss_bound.a expected=%.8f actual=%.8f\n", (double)(547.28125000), (double)(ss_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.b) != (845.78125000)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=ss_bound.b expected=%.8f actual=%.8f\n", (double)(845.78125000), (double)(ss_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((x7_in_xmm7) != (778.85937500)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=x7_in_xmm7 expected=%.8f actual=%.8f\n", (double)(778.85937500), (double)(x7_in_xmm7));
        exit(1);
    }
    g_abi_checks++;
    if ((x8_stk) != (191.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=x8_stk expected=%.6f actual=%.6f\n", (double)(191.312500f), (double)(x8_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x9_stk) != (-16.39062500)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=x9_stk expected=%.8f actual=%.8f\n", (double)(-16.39062500), (double)(x9_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.a) != (0.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=sm_stk.a expected=%.6f actual=%.6f\n", (double)(0.625000f), (double)(sm_stk.a));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.b) != (-173.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=sm_stk.b expected=%.6f actual=%.6f\n", (double)(-173.062500f), (double)(sm_stk.b));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.q) != ((int64_t)(-115701905293815504LL))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=sm_stk.q expected=%lld actual=%lld\n", (long long)((int64_t)(-115701905293815504LL)), (long long)(sm_stk.q));
        exit(1);
    }
    g_abi_checks++;
    if ((g9_tail) != ((int32_t)(650166799))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=g9_tail expected=%d actual=%d\n", (int)((int32_t)(650166799)), (int)(g9_tail));
        exit(1);
    }
    g_abi_checks++;
    if ((x10_tail) != (418.40625000)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=callee param=x10_tail expected=%.8f actual=%.8f\n", (double)(418.40625000), (double)(x10_tail));
        exit(1);
    }
    return (int64_t)(-41607791536386284LL);
}

double abi_deep_spill_rand(int32_t p0, _Bool p1, uint64_t p2, _Bool p3, SSpillSse16 p4, double p5, int8_t p6, uint32_t p7, int16_t p8, uint16_t p9, int64_t p10, SSpillSse16 p11, _Bool p12, uint64_t p13, uint16_t p14, int16_t p15, SSpillMix16 p16, int32_t p17) {
    g_abi_checks++;
    if ((p0) != ((int32_t)(-961552875))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p0 expected=%d actual=%d\n", (int)((int32_t)(-961552875)), (int)(p0));
        exit(1);
    }
    g_abi_checks++;
    if ((p1) != ((_Bool)0)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p1 expected=%d actual=%d\n", (int)((_Bool)0), (int)(p1));
        exit(1);
    }
    g_abi_checks++;
    if ((p2) != ((uint64_t)(549133011035207056ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p2 expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(549133011035207056ULL)), (unsigned long long)(p2));
        exit(1);
    }
    g_abi_checks++;
    if ((p3) != ((_Bool)0)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p3 expected=%d actual=%d\n", (int)((_Bool)0), (int)(p3));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.a) != (-16.23437500)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p4.a expected=%.8f actual=%.8f\n", (double)(-16.23437500), (double)(p4.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.b) != (-758.65625000)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p4.b expected=%.8f actual=%.8f\n", (double)(-758.65625000), (double)(p4.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p5) != (516.31250000)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p5 expected=%.8f actual=%.8f\n", (double)(516.31250000), (double)(p5));
        exit(1);
    }
    g_abi_checks++;
    if ((p6) != ((int8_t)(13))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p6 expected=%d actual=%d\n", (int)((int8_t)(13)), (int)(p6));
        exit(1);
    }
    g_abi_checks++;
    if ((p7) != ((uint32_t)(3590812448U))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p7 expected=%u actual=%u\n", (unsigned int)((uint32_t)(3590812448U)), (unsigned int)(p7));
        exit(1);
    }
    g_abi_checks++;
    if ((p8) != ((int16_t)(-17233))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p8 expected=%d actual=%d\n", (int)((int16_t)(-17233)), (int)(p8));
        exit(1);
    }
    g_abi_checks++;
    if ((p9) != ((uint16_t)(28066U))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p9 expected=%u actual=%u\n", (unsigned int)((uint16_t)(28066U)), (unsigned int)(p9));
        exit(1);
    }
    g_abi_checks++;
    if ((p10) != ((int64_t)(82451133092047170LL))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p10 expected=%lld actual=%lld\n", (long long)((int64_t)(82451133092047170LL)), (long long)(p10));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.a) != (-31.45312500)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p11.a expected=%.8f actual=%.8f\n", (double)(-31.45312500), (double)(p11.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.b) != (416.67187500)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p11.b expected=%.8f actual=%.8f\n", (double)(416.67187500), (double)(p11.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p12) != ((_Bool)0)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p12 expected=%d actual=%d\n", (int)((_Bool)0), (int)(p12));
        exit(1);
    }
    g_abi_checks++;
    if ((p13) != ((uint64_t)(627929020127915359ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p13 expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(627929020127915359ULL)), (unsigned long long)(p13));
        exit(1);
    }
    g_abi_checks++;
    if ((p14) != ((uint16_t)(47165U))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p14 expected=%u actual=%u\n", (unsigned int)((uint16_t)(47165U)), (unsigned int)(p14));
        exit(1);
    }
    g_abi_checks++;
    if ((p15) != ((int16_t)(6809))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p15 expected=%d actual=%d\n", (int)((int16_t)(6809)), (int)(p15));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.a) != (194.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p16.a expected=%.6f actual=%.6f\n", (double)(194.250000f), (double)(p16.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.b) != (182.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p16.b expected=%.6f actual=%.6f\n", (double)(182.437500f), (double)(p16.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.q) != ((int64_t)(21552502164133LL))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p16.q expected=%lld actual=%lld\n", (long long)((int64_t)(21552502164133LL)), (long long)(p16.q));
        exit(1);
    }
    g_abi_checks++;
    if ((p17) != ((int32_t)(-663758877))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=callee param=p17 expected=%d actual=%d\n", (int)((int32_t)(-663758877)), (int)(p17));
        exit(1);
    }
    return -227.17187500;
}

