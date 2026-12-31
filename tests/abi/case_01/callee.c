/* Auto-generated ABI callee (seed=1001) */
#include "abi_common.h"

SInt abi_small_0(int32_t p_i0, SInt p_s0, double p_d0, SSse p_s1, float p_f0, SMixA p_s2, int64_t p_q0, SMixB p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(-368570821))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(-368570821)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.a) != ((int16_t)(-15857))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s0.a expected=%d actual=%d\n", (int)((int16_t)(-15857)), (int)(p_s0.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.b) != ((int8_t)(-117))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s0.b expected=%d actual=%d\n", (int)((int8_t)(-117)), (int)(p_s0.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.c) != ((uint16_t)(16757U))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s0.c expected=%u actual=%u\n", (unsigned int)((uint16_t)(16757U)), (unsigned int)(p_s0.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (-915.71875000)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(-915.71875000), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.a) != (-41.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s1.a expected=%.6f actual=%.6f\n", (double)(-41.500000f), (double)(p_s1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.b) != (-229.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s1.b expected=%.6f actual=%.6f\n", (double)(-229.000000f), (double)(p_s1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.c) != (187.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s1.c expected=%.6f actual=%.6f\n", (double)(187.125000f), (double)(p_s1.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (-37.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(-37.562500f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.i) != ((int32_t)(-858046732))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s2.i expected=%d actual=%d\n", (int)((int32_t)(-858046732)), (int)(p_s2.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.f) != (-188.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s2.f expected=%.6f actual=%.6f\n", (double)(-188.000000f), (double)(p_s2.f));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.d) != (743.48437500)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s2.d expected=%.8f actual=%.8f\n", (double)(743.48437500), (double)(p_s2.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(111854803135193186LL))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(111854803135193186LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.x) != ((int16_t)(-20120))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s3.x expected=%d actual=%d\n", (int)((int16_t)(-20120)), (int)(p_s3.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.y) != ((uint16_t)(39182U))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s3.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(39182U)), (unsigned int)(p_s3.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.z) != (240.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s3.z expected=%.6f actual=%.6f\n", (double)(240.000000f), (double)(p_s3.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.w) != (-209.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=callee param=p_s3.w expected=%.6f actual=%.6f\n", (double)(-209.375000f), (double)(p_s3.w));
        exit(1);
    }
    return (SInt){ .a = (int16_t)(-17663), .b = (int8_t)(93), .c = (uint16_t)(11819U) };
}

SSse abi_small_1(int32_t p_i0, SSse p_s0, double p_d0, SMixA p_s1, float p_f0, SMixB p_s2, int64_t p_q0, SInt p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(-299355051))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(-299355051)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.a) != (255.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s0.a expected=%.6f actual=%.6f\n", (double)(255.750000f), (double)(p_s0.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.b) != (224.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s0.b expected=%.6f actual=%.6f\n", (double)(224.750000f), (double)(p_s0.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.c) != (166.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s0.c expected=%.6f actual=%.6f\n", (double)(166.312500f), (double)(p_s0.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (135.35937500)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(135.35937500), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.i) != ((int32_t)(-748397852))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s1.i expected=%d actual=%d\n", (int)((int32_t)(-748397852)), (int)(p_s1.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.f) != (-87.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s1.f expected=%.6f actual=%.6f\n", (double)(-87.312500f), (double)(p_s1.f));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.d) != (-456.67187500)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s1.d expected=%.8f actual=%.8f\n", (double)(-456.67187500), (double)(p_s1.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (-36.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(-36.875000f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.x) != ((int16_t)(15973))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s2.x expected=%d actual=%d\n", (int)((int16_t)(15973)), (int)(p_s2.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.y) != ((uint16_t)(57533U))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s2.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(57533U)), (unsigned int)(p_s2.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.z) != (18.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s2.z expected=%.6f actual=%.6f\n", (double)(18.375000f), (double)(p_s2.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.w) != (-43.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s2.w expected=%.6f actual=%.6f\n", (double)(-43.062500f), (double)(p_s2.w));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(-150249269422667925LL))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(-150249269422667925LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.a) != ((int16_t)(-5802))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s3.a expected=%d actual=%d\n", (int)((int16_t)(-5802)), (int)(p_s3.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.b) != ((int8_t)(-61))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s3.b expected=%d actual=%d\n", (int)((int8_t)(-61)), (int)(p_s3.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.c) != ((uint16_t)(47569U))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=callee param=p_s3.c expected=%u actual=%u\n", (unsigned int)((uint16_t)(47569U)), (unsigned int)(p_s3.c));
        exit(1);
    }
    return (SSse){ .a = -238.875000f, .b = -174.562500f, .c = 35.187500f };
}

SMixA abi_small_2(int32_t p_i0, SMixA p_s0, double p_d0, SMixB p_s1, float p_f0, SInt p_s2, int64_t p_q0, SSse p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(-897557949))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(-897557949)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.i) != ((int32_t)(72660591))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s0.i expected=%d actual=%d\n", (int)((int32_t)(72660591)), (int)(p_s0.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.f) != (-98.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s0.f expected=%.6f actual=%.6f\n", (double)(-98.500000f), (double)(p_s0.f));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.d) != (882.67187500)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s0.d expected=%.8f actual=%.8f\n", (double)(882.67187500), (double)(p_s0.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (-599.53125000)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(-599.53125000), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.x) != ((int16_t)(19489))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s1.x expected=%d actual=%d\n", (int)((int16_t)(19489)), (int)(p_s1.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.y) != ((uint16_t)(32168U))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s1.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(32168U)), (unsigned int)(p_s1.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.z) != (-180.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s1.z expected=%.6f actual=%.6f\n", (double)(-180.812500f), (double)(p_s1.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.w) != (196.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s1.w expected=%.6f actual=%.6f\n", (double)(196.812500f), (double)(p_s1.w));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (-54.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(-54.375000f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.a) != ((int16_t)(-19639))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s2.a expected=%d actual=%d\n", (int)((int16_t)(-19639)), (int)(p_s2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.b) != ((int8_t)(63))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s2.b expected=%d actual=%d\n", (int)((int8_t)(63)), (int)(p_s2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.c) != ((uint16_t)(60595U))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s2.c expected=%u actual=%u\n", (unsigned int)((uint16_t)(60595U)), (unsigned int)(p_s2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(-135495105189941563LL))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(-135495105189941563LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.a) != (-224.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s3.a expected=%.6f actual=%.6f\n", (double)(-224.625000f), (double)(p_s3.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.b) != (186.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s3.b expected=%.6f actual=%.6f\n", (double)(186.625000f), (double)(p_s3.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.c) != (64.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=callee param=p_s3.c expected=%.6f actual=%.6f\n", (double)(64.500000f), (double)(p_s3.c));
        exit(1);
    }
    return (SMixA){ .i = (int32_t)(146908256), .f = -235.937500f, .d = -332.28125000 };
}

SMixB abi_small_3(int32_t p_i0, SMixB p_s0, double p_d0, SInt p_s1, float p_f0, SSse p_s2, int64_t p_q0, SMixA p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(-557679138))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(-557679138)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.x) != ((int16_t)(-24596))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s0.x expected=%d actual=%d\n", (int)((int16_t)(-24596)), (int)(p_s0.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.y) != ((uint16_t)(23138U))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s0.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(23138U)), (unsigned int)(p_s0.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.z) != (131.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s0.z expected=%.6f actual=%.6f\n", (double)(131.500000f), (double)(p_s0.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.w) != (171.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s0.w expected=%.6f actual=%.6f\n", (double)(171.500000f), (double)(p_s0.w));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (-652.53125000)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(-652.53125000), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.a) != ((int16_t)(-17354))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s1.a expected=%d actual=%d\n", (int)((int16_t)(-17354)), (int)(p_s1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.b) != ((int8_t)(2))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s1.b expected=%d actual=%d\n", (int)((int8_t)(2)), (int)(p_s1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.c) != ((uint16_t)(60832U))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s1.c expected=%u actual=%u\n", (unsigned int)((uint16_t)(60832U)), (unsigned int)(p_s1.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (184.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(184.187500f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.a) != (-44.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s2.a expected=%.6f actual=%.6f\n", (double)(-44.750000f), (double)(p_s2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.b) != (178.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s2.b expected=%.6f actual=%.6f\n", (double)(178.625000f), (double)(p_s2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.c) != (-38.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s2.c expected=%.6f actual=%.6f\n", (double)(-38.750000f), (double)(p_s2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(-264281001176748816LL))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(-264281001176748816LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.i) != ((int32_t)(365392720))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s3.i expected=%d actual=%d\n", (int)((int32_t)(365392720)), (int)(p_s3.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.f) != (73.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s3.f expected=%.6f actual=%.6f\n", (double)(73.062500f), (double)(p_s3.f));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.d) != (-341.70312500)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=callee param=p_s3.d expected=%.8f actual=%.8f\n", (double)(-341.70312500), (double)(p_s3.d));
        exit(1);
    }
    return (SMixB){ .x = (int16_t)(-10468), .y = (uint16_t)(18321U), .z = -135.125000f, .w = -226.437500f };
}

