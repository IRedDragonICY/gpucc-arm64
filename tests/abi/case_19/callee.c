/* Auto-generated ABI callee (seed=4003) */
#include "abi_common.h"

int64_t abi_deep_spill_all(int8_t g0, uint8_t g1, int16_t g2, uint16_t g3, int32_t g4, SSpillInt16 si_bound, uint32_t g5_in_r9, int64_t g6_stk, uint64_t g7_stk, _Bool g8_bool_stk, float x0, double x1, float x2, double x3, float x4, double x5, float x6, SSpillSse16 ss_bound, double x7_in_xmm7, float x8_stk, double x9_stk, SSpillMix16 sm_stk, int32_t g9_tail, double x10_tail) {
    g_abi_checks++;
    if ((g0) != ((int8_t)(20))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=g0 expected=%d actual=%d\n", (int)((int8_t)(20)), (int)(g0));
        exit(1);
    }
    g_abi_checks++;
    if ((g1) != ((uint8_t)(75U))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=g1 expected=%u actual=%u\n", (unsigned int)((uint8_t)(75U)), (unsigned int)(g1));
        exit(1);
    }
    g_abi_checks++;
    if ((g2) != ((int16_t)(-20308))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=g2 expected=%d actual=%d\n", (int)((int16_t)(-20308)), (int)(g2));
        exit(1);
    }
    g_abi_checks++;
    if ((g3) != ((uint16_t)(58699U))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=g3 expected=%u actual=%u\n", (unsigned int)((uint16_t)(58699U)), (unsigned int)(g3));
        exit(1);
    }
    g_abi_checks++;
    if ((g4) != ((int32_t)(-238969516))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=g4 expected=%d actual=%d\n", (int)((int32_t)(-238969516)), (int)(g4));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.a) != ((int64_t)(-138325882680137257LL))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=si_bound.a expected=%lld actual=%lld\n", (long long)((int64_t)(-138325882680137257LL)), (long long)(si_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.b) != ((uint64_t)(1026557716924065233ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=si_bound.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(1026557716924065233ULL)), (unsigned long long)(si_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((g5_in_r9) != ((uint32_t)(790064846U))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=g5_in_r9 expected=%u actual=%u\n", (unsigned int)((uint32_t)(790064846U)), (unsigned int)(g5_in_r9));
        exit(1);
    }
    g_abi_checks++;
    if ((g6_stk) != ((int64_t)(-187571478422973001LL))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=g6_stk expected=%lld actual=%lld\n", (long long)((int64_t)(-187571478422973001LL)), (long long)(g6_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g7_stk) != ((uint64_t)(89332712444241570ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=g7_stk expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(89332712444241570ULL)), (unsigned long long)(g7_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g8_bool_stk) != ((_Bool)1)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=g8_bool_stk expected=%d actual=%d\n", (int)((_Bool)1), (int)(g8_bool_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x0) != (2.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=x0 expected=%.6f actual=%.6f\n", (double)(2.187500f), (double)(x0));
        exit(1);
    }
    g_abi_checks++;
    if ((x1) != (836.50000000)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=x1 expected=%.8f actual=%.8f\n", (double)(836.50000000), (double)(x1));
        exit(1);
    }
    g_abi_checks++;
    if ((x2) != (-23.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=x2 expected=%.6f actual=%.6f\n", (double)(-23.937500f), (double)(x2));
        exit(1);
    }
    g_abi_checks++;
    if ((x3) != (310.32812500)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=x3 expected=%.8f actual=%.8f\n", (double)(310.32812500), (double)(x3));
        exit(1);
    }
    g_abi_checks++;
    if ((x4) != (239.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=x4 expected=%.6f actual=%.6f\n", (double)(239.687500f), (double)(x4));
        exit(1);
    }
    g_abi_checks++;
    if ((x5) != (-958.12500000)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=x5 expected=%.8f actual=%.8f\n", (double)(-958.12500000), (double)(x5));
        exit(1);
    }
    g_abi_checks++;
    if ((x6) != (227.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=x6 expected=%.6f actual=%.6f\n", (double)(227.500000f), (double)(x6));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.a) != (935.21875000)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=ss_bound.a expected=%.8f actual=%.8f\n", (double)(935.21875000), (double)(ss_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.b) != (322.95312500)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=ss_bound.b expected=%.8f actual=%.8f\n", (double)(322.95312500), (double)(ss_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((x7_in_xmm7) != (491.14062500)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=x7_in_xmm7 expected=%.8f actual=%.8f\n", (double)(491.14062500), (double)(x7_in_xmm7));
        exit(1);
    }
    g_abi_checks++;
    if ((x8_stk) != (-90.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=x8_stk expected=%.6f actual=%.6f\n", (double)(-90.812500f), (double)(x8_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x9_stk) != (13.23437500)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=x9_stk expected=%.8f actual=%.8f\n", (double)(13.23437500), (double)(x9_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.d) != (-787.21875000)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=sm_stk.d expected=%.8f actual=%.8f\n", (double)(-787.21875000), (double)(sm_stk.d));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.c) != ((int8_t)(-15))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=sm_stk.c expected=%d actual=%d\n", (int)((int8_t)(-15)), (int)(sm_stk.c));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.s) != ((int16_t)(13616))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=sm_stk.s expected=%d actual=%d\n", (int)((int16_t)(13616)), (int)(sm_stk.s));
        exit(1);
    }
    g_abi_checks++;
    if ((g9_tail) != ((int32_t)(739538946))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=g9_tail expected=%d actual=%d\n", (int)((int32_t)(739538946)), (int)(g9_tail));
        exit(1);
    }
    g_abi_checks++;
    if ((x10_tail) != (730.39062500)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=callee param=x10_tail expected=%.8f actual=%.8f\n", (double)(730.39062500), (double)(x10_tail));
        exit(1);
    }
    return (int64_t)(4954581875235284LL);
}

double abi_deep_spill_rand(int32_t p0, uint64_t p1, _Bool p2, int32_t p3, SSpillMix16 p4, int8_t p5, uint8_t p6, double p7, int64_t p8, _Bool p9, float p10, SSpillMix16 p11, double p12, uint16_t p13, int64_t p14, uint8_t p15, SSpillSse16 p16, int32_t p17) {
    g_abi_checks++;
    if ((p0) != ((int32_t)(-331407327))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p0 expected=%d actual=%d\n", (int)((int32_t)(-331407327)), (int)(p0));
        exit(1);
    }
    g_abi_checks++;
    if ((p1) != ((uint64_t)(230121898271582566ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p1 expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(230121898271582566ULL)), (unsigned long long)(p1));
        exit(1);
    }
    g_abi_checks++;
    if ((p2) != ((_Bool)1)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p2 expected=%d actual=%d\n", (int)((_Bool)1), (int)(p2));
        exit(1);
    }
    g_abi_checks++;
    if ((p3) != ((int32_t)(515595699))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p3 expected=%d actual=%d\n", (int)((int32_t)(515595699)), (int)(p3));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.d) != (-408.67187500)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p4.d expected=%.8f actual=%.8f\n", (double)(-408.67187500), (double)(p4.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.c) != ((int8_t)(5))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p4.c expected=%d actual=%d\n", (int)((int8_t)(5)), (int)(p4.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.s) != ((int16_t)(-26658))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p4.s expected=%d actual=%d\n", (int)((int16_t)(-26658)), (int)(p4.s));
        exit(1);
    }
    g_abi_checks++;
    if ((p5) != ((int8_t)(-7))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p5 expected=%d actual=%d\n", (int)((int8_t)(-7)), (int)(p5));
        exit(1);
    }
    g_abi_checks++;
    if ((p6) != ((uint8_t)(181U))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p6 expected=%u actual=%u\n", (unsigned int)((uint8_t)(181U)), (unsigned int)(p6));
        exit(1);
    }
    g_abi_checks++;
    if ((p7) != (100.17187500)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p7 expected=%.8f actual=%.8f\n", (double)(100.17187500), (double)(p7));
        exit(1);
    }
    g_abi_checks++;
    if ((p8) != ((int64_t)(-99039164638973784LL))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p8 expected=%lld actual=%lld\n", (long long)((int64_t)(-99039164638973784LL)), (long long)(p8));
        exit(1);
    }
    g_abi_checks++;
    if ((p9) != ((_Bool)1)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p9 expected=%d actual=%d\n", (int)((_Bool)1), (int)(p9));
        exit(1);
    }
    g_abi_checks++;
    if ((p10) != (-113.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p10 expected=%.6f actual=%.6f\n", (double)(-113.000000f), (double)(p10));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.d) != (26.31250000)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p11.d expected=%.8f actual=%.8f\n", (double)(26.31250000), (double)(p11.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.c) != ((int8_t)(-110))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p11.c expected=%d actual=%d\n", (int)((int8_t)(-110)), (int)(p11.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.s) != ((int16_t)(15114))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p11.s expected=%d actual=%d\n", (int)((int16_t)(15114)), (int)(p11.s));
        exit(1);
    }
    g_abi_checks++;
    if ((p12) != (547.96875000)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p12 expected=%.8f actual=%.8f\n", (double)(547.96875000), (double)(p12));
        exit(1);
    }
    g_abi_checks++;
    if ((p13) != ((uint16_t)(55475U))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p13 expected=%u actual=%u\n", (unsigned int)((uint16_t)(55475U)), (unsigned int)(p13));
        exit(1);
    }
    g_abi_checks++;
    if ((p14) != ((int64_t)(140689167481556973LL))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p14 expected=%lld actual=%lld\n", (long long)((int64_t)(140689167481556973LL)), (long long)(p14));
        exit(1);
    }
    g_abi_checks++;
    if ((p15) != ((uint8_t)(142U))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p15 expected=%u actual=%u\n", (unsigned int)((uint8_t)(142U)), (unsigned int)(p15));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.a) != (115.67187500)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p16.a expected=%.8f actual=%.8f\n", (double)(115.67187500), (double)(p16.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.b) != (-774.10937500)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p16.b expected=%.8f actual=%.8f\n", (double)(-774.10937500), (double)(p16.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p17) != ((int32_t)(-522383981))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=callee param=p17 expected=%d actual=%d\n", (int)((int32_t)(-522383981)), (int)(p17));
        exit(1);
    }
    return 463.00000000;
}

