/* Auto-generated ABI callee (seed=4004) */
#include "abi_common.h"

int64_t abi_deep_spill_all(int8_t g0, uint8_t g1, int16_t g2, uint16_t g3, int32_t g4, SSpillInt16 si_bound, uint32_t g5_in_r9, int64_t g6_stk, uint64_t g7_stk, _Bool g8_bool_stk, float x0, double x1, float x2, double x3, float x4, double x5, float x6, SSpillSse16 ss_bound, double x7_in_xmm7, float x8_stk, double x9_stk, SSpillMix16 sm_stk, int32_t g9_tail, double x10_tail) {
    g_abi_checks++;
    if ((g0) != ((int8_t)(-82))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=g0 expected=%d actual=%d\n", (int)((int8_t)(-82)), (int)(g0));
        exit(1);
    }
    g_abi_checks++;
    if ((g1) != ((uint8_t)(246U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=g1 expected=%u actual=%u\n", (unsigned int)((uint8_t)(246U)), (unsigned int)(g1));
        exit(1);
    }
    g_abi_checks++;
    if ((g2) != ((int16_t)(-8042))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=g2 expected=%d actual=%d\n", (int)((int16_t)(-8042)), (int)(g2));
        exit(1);
    }
    g_abi_checks++;
    if ((g3) != ((uint16_t)(37981U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=g3 expected=%u actual=%u\n", (unsigned int)((uint16_t)(37981U)), (unsigned int)(g3));
        exit(1);
    }
    g_abi_checks++;
    if ((g4) != ((int32_t)(-916697993))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=g4 expected=%d actual=%d\n", (int)((int32_t)(-916697993)), (int)(g4));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.a) != ((int64_t)(-156490893199314571LL))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=si_bound.a expected=%lld actual=%lld\n", (long long)((int64_t)(-156490893199314571LL)), (long long)(si_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.b) != ((uint64_t)(314186231259381397ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=si_bound.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(314186231259381397ULL)), (unsigned long long)(si_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((g5_in_r9) != ((uint32_t)(2436704415U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=g5_in_r9 expected=%u actual=%u\n", (unsigned int)((uint32_t)(2436704415U)), (unsigned int)(g5_in_r9));
        exit(1);
    }
    g_abi_checks++;
    if ((g6_stk) != ((int64_t)(235642974374035947LL))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=g6_stk expected=%lld actual=%lld\n", (long long)((int64_t)(235642974374035947LL)), (long long)(g6_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g7_stk) != ((uint64_t)(935495315583253192ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=g7_stk expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(935495315583253192ULL)), (unsigned long long)(g7_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g8_bool_stk) != ((_Bool)1)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=g8_bool_stk expected=%d actual=%d\n", (int)((_Bool)1), (int)(g8_bool_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x0) != (91.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=x0 expected=%.6f actual=%.6f\n", (double)(91.812500f), (double)(x0));
        exit(1);
    }
    g_abi_checks++;
    if ((x1) != (-54.75000000)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=x1 expected=%.8f actual=%.8f\n", (double)(-54.75000000), (double)(x1));
        exit(1);
    }
    g_abi_checks++;
    if ((x2) != (144.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=x2 expected=%.6f actual=%.6f\n", (double)(144.250000f), (double)(x2));
        exit(1);
    }
    g_abi_checks++;
    if ((x3) != (686.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=x3 expected=%.8f actual=%.8f\n", (double)(686.18750000), (double)(x3));
        exit(1);
    }
    g_abi_checks++;
    if ((x4) != (221.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=x4 expected=%.6f actual=%.6f\n", (double)(221.062500f), (double)(x4));
        exit(1);
    }
    g_abi_checks++;
    if ((x5) != (799.09375000)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=x5 expected=%.8f actual=%.8f\n", (double)(799.09375000), (double)(x5));
        exit(1);
    }
    g_abi_checks++;
    if ((x6) != (79.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=x6 expected=%.6f actual=%.6f\n", (double)(79.500000f), (double)(x6));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.a) != (-316.10937500)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=ss_bound.a expected=%.8f actual=%.8f\n", (double)(-316.10937500), (double)(ss_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.b) != (523.20312500)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=ss_bound.b expected=%.8f actual=%.8f\n", (double)(523.20312500), (double)(ss_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((x7_in_xmm7) != (326.78125000)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=x7_in_xmm7 expected=%.8f actual=%.8f\n", (double)(326.78125000), (double)(x7_in_xmm7));
        exit(1);
    }
    g_abi_checks++;
    if ((x8_stk) != (-132.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=x8_stk expected=%.6f actual=%.6f\n", (double)(-132.687500f), (double)(x8_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x9_stk) != (913.76562500)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=x9_stk expected=%.8f actual=%.8f\n", (double)(913.76562500), (double)(x9_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.x) != ((int16_t)(-14766))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=sm_stk.x expected=%d actual=%d\n", (int)((int16_t)(-14766)), (int)(sm_stk.x));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.y) != ((uint16_t)(52409U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=sm_stk.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(52409U)), (unsigned int)(sm_stk.y));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.z) != (-166.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=sm_stk.z expected=%.6f actual=%.6f\n", (double)(-166.875000f), (double)(sm_stk.z));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.w) != (-173.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=sm_stk.w expected=%.6f actual=%.6f\n", (double)(-173.687500f), (double)(sm_stk.w));
        exit(1);
    }
    g_abi_checks++;
    if ((g9_tail) != ((int32_t)(-677781404))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=g9_tail expected=%d actual=%d\n", (int)((int32_t)(-677781404)), (int)(g9_tail));
        exit(1);
    }
    g_abi_checks++;
    if ((x10_tail) != (-982.89062500)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=callee param=x10_tail expected=%.8f actual=%.8f\n", (double)(-982.89062500), (double)(x10_tail));
        exit(1);
    }
    return (int64_t)(280213337116264677LL);
}

double abi_deep_spill_rand(uint16_t p0, uint16_t p1, uint8_t p2, double p3, SSpillInt16 p4, uint64_t p5, uint8_t p6, int32_t p7, int64_t p8, _Bool p9, uint32_t p10, SSpillMix16 p11, uint16_t p12, uint8_t p13, double p14, uint8_t p15, SSpillSse16 p16, int32_t p17) {
    g_abi_checks++;
    if ((p0) != ((uint16_t)(31294U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p0 expected=%u actual=%u\n", (unsigned int)((uint16_t)(31294U)), (unsigned int)(p0));
        exit(1);
    }
    g_abi_checks++;
    if ((p1) != ((uint16_t)(4395U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p1 expected=%u actual=%u\n", (unsigned int)((uint16_t)(4395U)), (unsigned int)(p1));
        exit(1);
    }
    g_abi_checks++;
    if ((p2) != ((uint8_t)(176U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p2 expected=%u actual=%u\n", (unsigned int)((uint8_t)(176U)), (unsigned int)(p2));
        exit(1);
    }
    g_abi_checks++;
    if ((p3) != (544.42187500)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p3 expected=%.8f actual=%.8f\n", (double)(544.42187500), (double)(p3));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.a) != ((int64_t)(-38699142485376214LL))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p4.a expected=%lld actual=%lld\n", (long long)((int64_t)(-38699142485376214LL)), (long long)(p4.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.b) != ((uint64_t)(749991846772738597ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p4.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(749991846772738597ULL)), (unsigned long long)(p4.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p5) != ((uint64_t)(411023823436608019ULL))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p5 expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(411023823436608019ULL)), (unsigned long long)(p5));
        exit(1);
    }
    g_abi_checks++;
    if ((p6) != ((uint8_t)(102U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p6 expected=%u actual=%u\n", (unsigned int)((uint8_t)(102U)), (unsigned int)(p6));
        exit(1);
    }
    g_abi_checks++;
    if ((p7) != ((int32_t)(343831343))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p7 expected=%d actual=%d\n", (int)((int32_t)(343831343)), (int)(p7));
        exit(1);
    }
    g_abi_checks++;
    if ((p8) != ((int64_t)(-181135257843861012LL))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p8 expected=%lld actual=%lld\n", (long long)((int64_t)(-181135257843861012LL)), (long long)(p8));
        exit(1);
    }
    g_abi_checks++;
    if ((p9) != ((_Bool)0)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p9 expected=%d actual=%d\n", (int)((_Bool)0), (int)(p9));
        exit(1);
    }
    g_abi_checks++;
    if ((p10) != ((uint32_t)(1882720370U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p10 expected=%u actual=%u\n", (unsigned int)((uint32_t)(1882720370U)), (unsigned int)(p10));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.x) != ((int16_t)(-5057))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p11.x expected=%d actual=%d\n", (int)((int16_t)(-5057)), (int)(p11.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.y) != ((uint16_t)(61050U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p11.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(61050U)), (unsigned int)(p11.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.z) != (-204.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p11.z expected=%.6f actual=%.6f\n", (double)(-204.250000f), (double)(p11.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.w) != (88.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p11.w expected=%.6f actual=%.6f\n", (double)(88.312500f), (double)(p11.w));
        exit(1);
    }
    g_abi_checks++;
    if ((p12) != ((uint16_t)(21437U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p12 expected=%u actual=%u\n", (unsigned int)((uint16_t)(21437U)), (unsigned int)(p12));
        exit(1);
    }
    g_abi_checks++;
    if ((p13) != ((uint8_t)(55U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p13 expected=%u actual=%u\n", (unsigned int)((uint8_t)(55U)), (unsigned int)(p13));
        exit(1);
    }
    g_abi_checks++;
    if ((p14) != (-89.12500000)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p14 expected=%.8f actual=%.8f\n", (double)(-89.12500000), (double)(p14));
        exit(1);
    }
    g_abi_checks++;
    if ((p15) != ((uint8_t)(73U))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p15 expected=%u actual=%u\n", (unsigned int)((uint8_t)(73U)), (unsigned int)(p15));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.a) != (890.93750000)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p16.a expected=%.8f actual=%.8f\n", (double)(890.93750000), (double)(p16.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.b) != (-152.15625000)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p16.b expected=%.8f actual=%.8f\n", (double)(-152.15625000), (double)(p16.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p17) != ((int32_t)(900317807))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=callee param=p17 expected=%d actual=%d\n", (int)((int32_t)(900317807)), (int)(p17));
        exit(1);
    }
    return -209.95312500;
}

