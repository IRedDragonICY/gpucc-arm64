/* Auto-generated ABI callee (seed=7003) */
#include "abi_common.h"

SInt abi_small_0(int32_t p_i0, SInt p_s0, double p_d0, SSse p_s1, float p_f0, SMixA p_s2, int64_t p_q0, SMixB p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(523442496))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(523442496)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.a) != ((int32_t)(-15922808))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s0.a expected=%d actual=%d\n", (int)((int32_t)(-15922808)), (int)(p_s0.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.b) != ((int32_t)(-220506841))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s0.b expected=%d actual=%d\n", (int)((int32_t)(-220506841)), (int)(p_s0.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.c) != ((int16_t)(16235))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s0.c expected=%d actual=%d\n", (int)((int16_t)(16235)), (int)(p_s0.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.d) != ((int8_t)(-112))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s0.d expected=%d actual=%d\n", (int)((int8_t)(-112)), (int)(p_s0.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (-370.10937500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(-370.10937500), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.a) != (-644.40625000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s1.a expected=%.8f actual=%.8f\n", (double)(-644.40625000), (double)(p_s1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.b) != (144.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s1.b expected=%.6f actual=%.6f\n", (double)(144.125000f), (double)(p_s1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (202.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(202.375000f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.i) != ((int32_t)(24958313))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s2.i expected=%d actual=%d\n", (int)((int32_t)(24958313)), (int)(p_s2.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.f) != (24.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s2.f expected=%.6f actual=%.6f\n", (double)(24.625000f), (double)(p_s2.f));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.d) != (-781.03125000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s2.d expected=%.8f actual=%.8f\n", (double)(-781.03125000), (double)(p_s2.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(51660194906366619LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(51660194906366619LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.x) != ((int16_t)(-9025))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s3.x expected=%d actual=%d\n", (int)((int16_t)(-9025)), (int)(p_s3.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.y) != ((uint16_t)(32691U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s3.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(32691U)), (unsigned int)(p_s3.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.z) != (41.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s3.z expected=%.6f actual=%.6f\n", (double)(41.312500f), (double)(p_s3.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.w) != (-254.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=callee param=p_s3.w expected=%.6f actual=%.6f\n", (double)(-254.437500f), (double)(p_s3.w));
        exit(1);
    }
    return (SInt){ .a = (int32_t)(626178940), .b = (int32_t)(-868066468), .c = (int16_t)(-2549), .d = (int8_t)(-56) };
}

SSse abi_small_1(int32_t p_i0, SSse p_s0, double p_d0, SMixA p_s1, float p_f0, SMixB p_s2, int64_t p_q0, SInt p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(336856672))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(336856672)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.a) != (204.70312500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s0.a expected=%.8f actual=%.8f\n", (double)(204.70312500), (double)(p_s0.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.b) != (-244.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s0.b expected=%.6f actual=%.6f\n", (double)(-244.125000f), (double)(p_s0.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (124.85937500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(124.85937500), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.i) != ((int32_t)(-344967129))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s1.i expected=%d actual=%d\n", (int)((int32_t)(-344967129)), (int)(p_s1.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.f) != (63.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s1.f expected=%.6f actual=%.6f\n", (double)(63.375000f), (double)(p_s1.f));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.d) != (-149.43750000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s1.d expected=%.8f actual=%.8f\n", (double)(-149.43750000), (double)(p_s1.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (146.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(146.000000f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.x) != ((int16_t)(-22707))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s2.x expected=%d actual=%d\n", (int)((int16_t)(-22707)), (int)(p_s2.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.y) != ((uint16_t)(50183U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s2.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(50183U)), (unsigned int)(p_s2.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.z) != (234.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s2.z expected=%.6f actual=%.6f\n", (double)(234.875000f), (double)(p_s2.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.w) != (-37.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s2.w expected=%.6f actual=%.6f\n", (double)(-37.625000f), (double)(p_s2.w));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(-164314915175193205LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(-164314915175193205LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.a) != ((int32_t)(368324451))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s3.a expected=%d actual=%d\n", (int)((int32_t)(368324451)), (int)(p_s3.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.b) != ((int32_t)(-450675944))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s3.b expected=%d actual=%d\n", (int)((int32_t)(-450675944)), (int)(p_s3.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.c) != ((int16_t)(-14140))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s3.c expected=%d actual=%d\n", (int)((int16_t)(-14140)), (int)(p_s3.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.d) != ((int8_t)(-69))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=callee param=p_s3.d expected=%d actual=%d\n", (int)((int8_t)(-69)), (int)(p_s3.d));
        exit(1);
    }
    return (SSse){ .a = 927.32812500, .b = 153.062500f };
}

SMixA abi_small_2(int32_t p_i0, SMixA p_s0, double p_d0, SMixB p_s1, float p_f0, SInt p_s2, int64_t p_q0, SSse p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(519935209))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(519935209)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.i) != ((int32_t)(263185246))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s0.i expected=%d actual=%d\n", (int)((int32_t)(263185246)), (int)(p_s0.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.f) != (207.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s0.f expected=%.6f actual=%.6f\n", (double)(207.437500f), (double)(p_s0.f));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.d) != (374.20312500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s0.d expected=%.8f actual=%.8f\n", (double)(374.20312500), (double)(p_s0.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (-729.37500000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(-729.37500000), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.x) != ((int16_t)(11234))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s1.x expected=%d actual=%d\n", (int)((int16_t)(11234)), (int)(p_s1.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.y) != ((uint16_t)(21502U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s1.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(21502U)), (unsigned int)(p_s1.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.z) != (157.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s1.z expected=%.6f actual=%.6f\n", (double)(157.187500f), (double)(p_s1.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.w) != (-254.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s1.w expected=%.6f actual=%.6f\n", (double)(-254.875000f), (double)(p_s1.w));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (-91.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(-91.375000f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.a) != ((int32_t)(-831869324))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s2.a expected=%d actual=%d\n", (int)((int32_t)(-831869324)), (int)(p_s2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.b) != ((int32_t)(-631365542))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s2.b expected=%d actual=%d\n", (int)((int32_t)(-631365542)), (int)(p_s2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.c) != ((int16_t)(-2188))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s2.c expected=%d actual=%d\n", (int)((int16_t)(-2188)), (int)(p_s2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.d) != ((int8_t)(20))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s2.d expected=%d actual=%d\n", (int)((int8_t)(20)), (int)(p_s2.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(55398986079162789LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(55398986079162789LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.a) != (-368.34375000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s3.a expected=%.8f actual=%.8f\n", (double)(-368.34375000), (double)(p_s3.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.b) != (192.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=callee param=p_s3.b expected=%.6f actual=%.6f\n", (double)(192.625000f), (double)(p_s3.b));
        exit(1);
    }
    return (SMixA){ .i = (int32_t)(445117180), .f = 126.750000f, .d = 602.20312500 };
}

SMixB abi_small_3(int32_t p_i0, SMixB p_s0, double p_d0, SInt p_s1, float p_f0, SSse p_s2, int64_t p_q0, SMixA p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(-455039652))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(-455039652)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.x) != ((int16_t)(22747))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s0.x expected=%d actual=%d\n", (int)((int16_t)(22747)), (int)(p_s0.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.y) != ((uint16_t)(40210U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s0.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(40210U)), (unsigned int)(p_s0.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.z) != (-145.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s0.z expected=%.6f actual=%.6f\n", (double)(-145.312500f), (double)(p_s0.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.w) != (-59.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s0.w expected=%.6f actual=%.6f\n", (double)(-59.125000f), (double)(p_s0.w));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (934.07812500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(934.07812500), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.a) != ((int32_t)(-396897622))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s1.a expected=%d actual=%d\n", (int)((int32_t)(-396897622)), (int)(p_s1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.b) != ((int32_t)(900605788))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s1.b expected=%d actual=%d\n", (int)((int32_t)(900605788)), (int)(p_s1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.c) != ((int16_t)(394))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s1.c expected=%d actual=%d\n", (int)((int16_t)(394)), (int)(p_s1.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.d) != ((int8_t)(73))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s1.d expected=%d actual=%d\n", (int)((int8_t)(73)), (int)(p_s1.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (111.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(111.250000f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.a) != (343.57812500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s2.a expected=%.8f actual=%.8f\n", (double)(343.57812500), (double)(p_s2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.b) != (-122.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s2.b expected=%.6f actual=%.6f\n", (double)(-122.687500f), (double)(p_s2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(231635082748743949LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(231635082748743949LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.i) != ((int32_t)(970986609))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s3.i expected=%d actual=%d\n", (int)((int32_t)(970986609)), (int)(p_s3.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.f) != (221.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s3.f expected=%.6f actual=%.6f\n", (double)(221.125000f), (double)(p_s3.f));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.d) != (-226.06250000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=callee param=p_s3.d expected=%.8f actual=%.8f\n", (double)(-226.06250000), (double)(p_s3.d));
        exit(1);
    }
    return (SMixB){ .x = (int16_t)(-26478), .y = (uint16_t)(59806U), .z = -178.937500f, .w = 92.875000f };
}

SLargeA abi_large_0(int64_t g1, int32_t g2, SLargeB big1, uint16_t g3, double x1, int8_t g4, uint64_t g5, int32_t g6, float x2, int64_t g7, SLargeA big2, double x3) {
    g_abi_checks++;
    if ((g1) != ((int64_t)(99025872117798920LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=g1 expected=%lld actual=%lld\n", (long long)((int64_t)(99025872117798920LL)), (long long)(g1));
        exit(1);
    }
    g_abi_checks++;
    if ((g2) != ((int32_t)(545748058))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=g2 expected=%d actual=%d\n", (int)((int32_t)(545748058)), (int)(g2));
        exit(1);
    }
    g_abi_checks++;
    if ((big1.a) != ((int64_t)(-115928373167261379LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=big1.a expected=%lld actual=%lld\n", (long long)((int64_t)(-115928373167261379LL)), (long long)(big1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((big1.b) != (-532.04687500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=big1.b expected=%.8f actual=%.8f\n", (double)(-532.04687500), (double)(big1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((big1.c) != ((int64_t)(-11282738366197604LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=big1.c expected=%lld actual=%lld\n", (long long)((int64_t)(-11282738366197604LL)), (long long)(big1.c));
        exit(1);
    }
    g_abi_checks++;
    if ((big1.d) != (883.39062500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=big1.d expected=%.8f actual=%.8f\n", (double)(883.39062500), (double)(big1.d));
        exit(1);
    }
    g_abi_checks++;
    if ((big1.e) != ((uint32_t)(3810519828U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=big1.e expected=%u actual=%u\n", (unsigned int)((uint32_t)(3810519828U)), (unsigned int)(big1.e));
        exit(1);
    }
    g_abi_checks++;
    if ((big1.f) != (-45.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=big1.f expected=%.6f actual=%.6f\n", (double)(-45.500000f), (double)(big1.f));
        exit(1);
    }
    g_abi_checks++;
    if ((big1.g) != ((int64_t)(133951691169860223LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=big1.g expected=%lld actual=%lld\n", (long long)((int64_t)(133951691169860223LL)), (long long)(big1.g));
        exit(1);
    }
    g_abi_checks++;
    if ((big1.h) != ((uint64_t)(415651973953414442ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=big1.h expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(415651973953414442ULL)), (unsigned long long)(big1.h));
        exit(1);
    }
    g_abi_checks++;
    if ((g3) != ((uint16_t)(6976U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=g3 expected=%u actual=%u\n", (unsigned int)((uint16_t)(6976U)), (unsigned int)(g3));
        exit(1);
    }
    g_abi_checks++;
    if ((x1) != (-788.92187500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=x1 expected=%.8f actual=%.8f\n", (double)(-788.92187500), (double)(x1));
        exit(1);
    }
    g_abi_checks++;
    if ((g4) != ((int8_t)(23))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=g4 expected=%d actual=%d\n", (int)((int8_t)(23)), (int)(g4));
        exit(1);
    }
    g_abi_checks++;
    if ((g5) != ((uint64_t)(158623199607094746ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=g5 expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(158623199607094746ULL)), (unsigned long long)(g5));
        exit(1);
    }
    g_abi_checks++;
    if ((g6) != ((int32_t)(-343408457))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=g6 expected=%d actual=%d\n", (int)((int32_t)(-343408457)), (int)(g6));
        exit(1);
    }
    g_abi_checks++;
    if ((x2) != (-78.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=x2 expected=%.6f actual=%.6f\n", (double)(-78.187500f), (double)(x2));
        exit(1);
    }
    g_abi_checks++;
    if ((g7) != ((int64_t)(205308084084708888LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=g7 expected=%lld actual=%lld\n", (long long)((int64_t)(205308084084708888LL)), (long long)(g7));
        exit(1);
    }
    g_abi_checks++;
    if ((big2.a) != ((uint64_t)(938261562125754484ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=big2.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(938261562125754484ULL)), (unsigned long long)(big2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((big2.b) != ((uint64_t)(845566796921683519ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=big2.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(845566796921683519ULL)), (unsigned long long)(big2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((big2.c) != ((uint8_t)(116U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=big2.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(116U)), (unsigned int)(big2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((x3) != (479.48437500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=callee param=x3 expected=%.8f actual=%.8f\n", (double)(479.48437500), (double)(x3));
        exit(1);
    }
    return (SLargeA){ .a = (uint64_t)(961343082179730122ULL), .b = (uint64_t)(342258190892148324ULL), .c = (uint8_t)(113U) };
}

SLargeB abi_large_1(int64_t g1, int32_t g2, SLargeA big1, uint16_t g3, double x1, int8_t g4, uint64_t g5, int32_t g6, float x2, int64_t g7, SLargeB big2, double x3) {
    g_abi_checks++;
    if ((g1) != ((int64_t)(-264449693888025503LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=g1 expected=%lld actual=%lld\n", (long long)((int64_t)(-264449693888025503LL)), (long long)(g1));
        exit(1);
    }
    g_abi_checks++;
    if ((g2) != ((int32_t)(-175519625))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=g2 expected=%d actual=%d\n", (int)((int32_t)(-175519625)), (int)(g2));
        exit(1);
    }
    g_abi_checks++;
    if ((big1.a) != ((uint64_t)(102652024775727992ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=big1.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(102652024775727992ULL)), (unsigned long long)(big1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((big1.b) != ((uint64_t)(778495410312165629ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=big1.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(778495410312165629ULL)), (unsigned long long)(big1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((big1.c) != ((uint8_t)(21U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=big1.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(21U)), (unsigned int)(big1.c));
        exit(1);
    }
    g_abi_checks++;
    if ((g3) != ((uint16_t)(817U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=g3 expected=%u actual=%u\n", (unsigned int)((uint16_t)(817U)), (unsigned int)(g3));
        exit(1);
    }
    g_abi_checks++;
    if ((x1) != (883.95312500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=x1 expected=%.8f actual=%.8f\n", (double)(883.95312500), (double)(x1));
        exit(1);
    }
    g_abi_checks++;
    if ((g4) != ((int8_t)(78))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=g4 expected=%d actual=%d\n", (int)((int8_t)(78)), (int)(g4));
        exit(1);
    }
    g_abi_checks++;
    if ((g5) != ((uint64_t)(663680428169316088ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=g5 expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(663680428169316088ULL)), (unsigned long long)(g5));
        exit(1);
    }
    g_abi_checks++;
    if ((g6) != ((int32_t)(101497727))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=g6 expected=%d actual=%d\n", (int)((int32_t)(101497727)), (int)(g6));
        exit(1);
    }
    g_abi_checks++;
    if ((x2) != (-95.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=x2 expected=%.6f actual=%.6f\n", (double)(-95.687500f), (double)(x2));
        exit(1);
    }
    g_abi_checks++;
    if ((g7) != ((int64_t)(-191546634104655932LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=g7 expected=%lld actual=%lld\n", (long long)((int64_t)(-191546634104655932LL)), (long long)(g7));
        exit(1);
    }
    g_abi_checks++;
    if ((big2.a) != ((int64_t)(55486786155853657LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=big2.a expected=%lld actual=%lld\n", (long long)((int64_t)(55486786155853657LL)), (long long)(big2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((big2.b) != (-401.20312500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=big2.b expected=%.8f actual=%.8f\n", (double)(-401.20312500), (double)(big2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((big2.c) != ((int64_t)(-245660571727918651LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=big2.c expected=%lld actual=%lld\n", (long long)((int64_t)(-245660571727918651LL)), (long long)(big2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((big2.d) != (-198.51562500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=big2.d expected=%.8f actual=%.8f\n", (double)(-198.51562500), (double)(big2.d));
        exit(1);
    }
    g_abi_checks++;
    if ((big2.e) != ((uint32_t)(799861265U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=big2.e expected=%u actual=%u\n", (unsigned int)((uint32_t)(799861265U)), (unsigned int)(big2.e));
        exit(1);
    }
    g_abi_checks++;
    if ((big2.f) != (-38.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=big2.f expected=%.6f actual=%.6f\n", (double)(-38.125000f), (double)(big2.f));
        exit(1);
    }
    g_abi_checks++;
    if ((big2.g) != ((int64_t)(-142570818985834959LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=big2.g expected=%lld actual=%lld\n", (long long)((int64_t)(-142570818985834959LL)), (long long)(big2.g));
        exit(1);
    }
    g_abi_checks++;
    if ((big2.h) != ((uint64_t)(463866010173004568ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=big2.h expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(463866010173004568ULL)), (unsigned long long)(big2.h));
        exit(1);
    }
    g_abi_checks++;
    if ((x3) != (-109.71875000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=callee param=x3 expected=%.8f actual=%.8f\n", (double)(-109.71875000), (double)(x3));
        exit(1);
    }
    return (SLargeB){ .a = (int64_t)(-117414407656410511LL), .b = -244.39062500, .c = (int64_t)(-193525844194877827LL), .d = -793.23437500, .e = (uint32_t)(2975569023U), .f = -250.000000f, .g = (int64_t)(116197824872555895LL), .h = (uint64_t)(642427886571154733ULL) };
}

SBf0 abi_bitfield_0(SBf0 byval, SBf0 *byptr, int32_t tag, double dx) {
    g_abi_checks++;
    if ((byval.a) != (27U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=byval.a expected=%u actual=%u\n", (unsigned int)(27U), (unsigned int)(byval.a));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.b) != ((-16))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=byval.b expected=%d actual=%d\n", (int)((-16)), (int)(byval.b));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.c) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=byval.c expected=%d actual=%d\n", (int)((1)), (int)(byval.c));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.d) != (73800U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=byval.d expected=%u actual=%u\n", (unsigned int)(73800U), (unsigned int)(byval.d));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.tail) != ((int16_t)(19245))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=byval.tail expected=%d actual=%d\n", (int)((int16_t)(19245)), (int)(byval.tail));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).a) != (27U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=byptr.a expected=%u actual=%u\n", (unsigned int)(27U), (unsigned int)((*byptr).a));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).b) != ((-16))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=byptr.b expected=%d actual=%d\n", (int)((-16)), (int)((*byptr).b));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).c) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=byptr.c expected=%d actual=%d\n", (int)((1)), (int)((*byptr).c));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).d) != (73800U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=byptr.d expected=%u actual=%u\n", (unsigned int)(73800U), (unsigned int)((*byptr).d));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).tail) != ((int16_t)(19245))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=byptr.tail expected=%d actual=%d\n", (int)((int16_t)(19245)), (int)((*byptr).tail));
        exit(1);
    }
    g_abi_checks++;
    if ((tag) != ((int32_t)(175958273))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=tag expected=%d actual=%d\n", (int)((int32_t)(175958273)), (int)(tag));
        exit(1);
    }
    g_abi_checks++;
    if ((dx) != (-0.37500000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=callee param=dx expected=%.8f actual=%.8f\n", (double)(-0.37500000), (double)(dx));
        exit(1);
    }
    byptr->a = 0U;
    byptr->b = (-16);
    byptr->c = (1);
    byptr->d = 524287U;
    byptr->tail = (int16_t)(-1621);
    return (SBf0){ .a = 31U, .b = (-8), .c = (4095), .d = 524287U, .tail = (int16_t)(-15414) };
}

SBf1 abi_bitfield_1(SBf1 byval, SBf1 *byptr, int32_t tag, double dx) {
    g_abi_checks++;
    if ((byval.a) != (14U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=callee param=byval.a expected=%u actual=%u\n", (unsigned int)(14U), (unsigned int)(byval.a));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.b) != ((-64))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=callee param=byval.b expected=%d actual=%d\n", (int)((-64)), (int)(byval.b));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.c) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=callee param=byval.c expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(byval.c));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.d) != ((-1024))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=callee param=byval.d expected=%d actual=%d\n", (int)((-1024)), (int)(byval.d));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).a) != (14U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=callee param=byptr.a expected=%u actual=%u\n", (unsigned int)(14U), (unsigned int)((*byptr).a));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).b) != ((-64))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=callee param=byptr.b expected=%d actual=%d\n", (int)((-64)), (int)((*byptr).b));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).c) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=callee param=byptr.c expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)((*byptr).c));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).d) != ((-1024))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=callee param=byptr.d expected=%d actual=%d\n", (int)((-1024)), (int)((*byptr).d));
        exit(1);
    }
    g_abi_checks++;
    if ((tag) != ((int32_t)(945738591))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=callee param=tag expected=%d actual=%d\n", (int)((int32_t)(945738591)), (int)(tag));
        exit(1);
    }
    g_abi_checks++;
    if ((dx) != (-443.70312500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=callee param=dx expected=%.8f actual=%.8f\n", (double)(-443.70312500), (double)(dx));
        exit(1);
    }
    byptr->a = 1U;
    byptr->b = (-1);
    byptr->c = 511U;
    byptr->d = (1023);
    return (SBf1){ .a = 31U, .b = (-64), .c = 0U, .d = (1023) };
}

SBf2 abi_bitfield_2(SBf2 byval, SBf2 *byptr, int32_t tag, double dx) {
    g_abi_checks++;
    if ((byval.a) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=callee param=byval.a expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(byval.a));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=callee param=byval.b expected=%d actual=%d\n", (int)((0)), (int)(byval.b));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.c) != (16383U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=callee param=byval.c expected=%u actual=%u\n", (unsigned int)(16383U), (unsigned int)(byval.c));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.d) != (987.65625000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=callee param=byval.d expected=%.8f actual=%.8f\n", (double)(987.65625000), (double)(byval.d));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).a) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=callee param=byptr.a expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)((*byptr).a));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=callee param=byptr.b expected=%d actual=%d\n", (int)((0)), (int)((*byptr).b));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).c) != (16383U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=callee param=byptr.c expected=%u actual=%u\n", (unsigned int)(16383U), (unsigned int)((*byptr).c));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).d) != (987.65625000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=callee param=byptr.d expected=%.8f actual=%.8f\n", (double)(987.65625000), (double)((*byptr).d));
        exit(1);
    }
    g_abi_checks++;
    if ((tag) != ((int32_t)(-336702730))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=callee param=tag expected=%d actual=%d\n", (int)((int32_t)(-336702730)), (int)(tag));
        exit(1);
    }
    g_abi_checks++;
    if ((dx) != (-855.51562500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=callee param=dx expected=%.8f actual=%.8f\n", (double)(-855.51562500), (double)(dx));
        exit(1);
    }
    byptr->a = 2047U;
    byptr->b = (-1);
    byptr->c = 0U;
    byptr->d = -662.87500000;
    return (SBf2){ .a = 0U, .b = (-4096), .c = 16383U, .d = -954.79687500 };
}

int64_t abi_deep_spill_all(int8_t g0, uint8_t g1, int16_t g2, uint16_t g3, int32_t g4, SSpillInt16 si_bound, uint32_t g5_in_r9, int64_t g6_stk, uint64_t g7_stk, _Bool g8_bool_stk, float x0, double x1, float x2, double x3, float x4, double x5, float x6, SSpillSse16 ss_bound, double x7_in_xmm7, float x8_stk, double x9_stk, SSpillMix16 sm_stk, int32_t g9_tail, double x10_tail) {
    g_abi_checks++;
    if ((g0) != ((int8_t)(-38))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=g0 expected=%d actual=%d\n", (int)((int8_t)(-38)), (int)(g0));
        exit(1);
    }
    g_abi_checks++;
    if ((g1) != ((uint8_t)(149U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=g1 expected=%u actual=%u\n", (unsigned int)((uint8_t)(149U)), (unsigned int)(g1));
        exit(1);
    }
    g_abi_checks++;
    if ((g2) != ((int16_t)(-13081))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=g2 expected=%d actual=%d\n", (int)((int16_t)(-13081)), (int)(g2));
        exit(1);
    }
    g_abi_checks++;
    if ((g3) != ((uint16_t)(57369U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=g3 expected=%u actual=%u\n", (unsigned int)((uint16_t)(57369U)), (unsigned int)(g3));
        exit(1);
    }
    g_abi_checks++;
    if ((g4) != ((int32_t)(241859261))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=g4 expected=%d actual=%d\n", (int)((int32_t)(241859261)), (int)(g4));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.a) != ((int64_t)(-14752100505180356LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=si_bound.a expected=%lld actual=%lld\n", (long long)((int64_t)(-14752100505180356LL)), (long long)(si_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((si_bound.b) != ((uint64_t)(21755713673176755ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=si_bound.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(21755713673176755ULL)), (unsigned long long)(si_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((g5_in_r9) != ((uint32_t)(3153168723U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=g5_in_r9 expected=%u actual=%u\n", (unsigned int)((uint32_t)(3153168723U)), (unsigned int)(g5_in_r9));
        exit(1);
    }
    g_abi_checks++;
    if ((g6_stk) != ((int64_t)(288007615195899247LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=g6_stk expected=%lld actual=%lld\n", (long long)((int64_t)(288007615195899247LL)), (long long)(g6_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g7_stk) != ((uint64_t)(674976428394035378ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=g7_stk expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(674976428394035378ULL)), (unsigned long long)(g7_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((g8_bool_stk) != ((_Bool)1)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=g8_bool_stk expected=%d actual=%d\n", (int)((_Bool)1), (int)(g8_bool_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x0) != (-169.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=x0 expected=%.6f actual=%.6f\n", (double)(-169.187500f), (double)(x0));
        exit(1);
    }
    g_abi_checks++;
    if ((x1) != (67.29687500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=x1 expected=%.8f actual=%.8f\n", (double)(67.29687500), (double)(x1));
        exit(1);
    }
    g_abi_checks++;
    if ((x2) != (-157.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=x2 expected=%.6f actual=%.6f\n", (double)(-157.375000f), (double)(x2));
        exit(1);
    }
    g_abi_checks++;
    if ((x3) != (66.93750000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=x3 expected=%.8f actual=%.8f\n", (double)(66.93750000), (double)(x3));
        exit(1);
    }
    g_abi_checks++;
    if ((x4) != (-88.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=x4 expected=%.6f actual=%.6f\n", (double)(-88.375000f), (double)(x4));
        exit(1);
    }
    g_abi_checks++;
    if ((x5) != (896.95312500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=x5 expected=%.8f actual=%.8f\n", (double)(896.95312500), (double)(x5));
        exit(1);
    }
    g_abi_checks++;
    if ((x6) != (-14.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=x6 expected=%.6f actual=%.6f\n", (double)(-14.875000f), (double)(x6));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.a) != (-163.15625000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=ss_bound.a expected=%.8f actual=%.8f\n", (double)(-163.15625000), (double)(ss_bound.a));
        exit(1);
    }
    g_abi_checks++;
    if ((ss_bound.b) != (-903.67187500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=ss_bound.b expected=%.8f actual=%.8f\n", (double)(-903.67187500), (double)(ss_bound.b));
        exit(1);
    }
    g_abi_checks++;
    if ((x7_in_xmm7) != (978.00000000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=x7_in_xmm7 expected=%.8f actual=%.8f\n", (double)(978.00000000), (double)(x7_in_xmm7));
        exit(1);
    }
    g_abi_checks++;
    if ((x8_stk) != (81.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=x8_stk expected=%.6f actual=%.6f\n", (double)(81.000000f), (double)(x8_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((x9_stk) != (-774.78125000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=x9_stk expected=%.8f actual=%.8f\n", (double)(-774.78125000), (double)(x9_stk));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.i) != ((int32_t)(-41616084))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=sm_stk.i expected=%d actual=%d\n", (int)((int32_t)(-41616084)), (int)(sm_stk.i));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.f) != (-173.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=sm_stk.f expected=%.6f actual=%.6f\n", (double)(-173.687500f), (double)(sm_stk.f));
        exit(1);
    }
    g_abi_checks++;
    if ((sm_stk.d) != (-767.42187500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=sm_stk.d expected=%.8f actual=%.8f\n", (double)(-767.42187500), (double)(sm_stk.d));
        exit(1);
    }
    g_abi_checks++;
    if ((g9_tail) != ((int32_t)(503319564))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=g9_tail expected=%d actual=%d\n", (int)((int32_t)(503319564)), (int)(g9_tail));
        exit(1);
    }
    g_abi_checks++;
    if ((x10_tail) != (246.17187500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=callee param=x10_tail expected=%.8f actual=%.8f\n", (double)(246.17187500), (double)(x10_tail));
        exit(1);
    }
    return (int64_t)(134918566053113884LL);
}

double abi_deep_spill_rand(float p0, float p1, int8_t p2, float p3, SSpillInt16 p4, int64_t p5, int32_t p6, int64_t p7, int64_t p8, uint16_t p9, int32_t p10, SSpillSse16 p11, uint16_t p12, uint8_t p13, uint16_t p14, double p15, SSpillInt16 p16, double p17) {
    g_abi_checks++;
    if ((p0) != (-244.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p0 expected=%.6f actual=%.6f\n", (double)(-244.125000f), (double)(p0));
        exit(1);
    }
    g_abi_checks++;
    if ((p1) != (-124.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p1 expected=%.6f actual=%.6f\n", (double)(-124.000000f), (double)(p1));
        exit(1);
    }
    g_abi_checks++;
    if ((p2) != ((int8_t)(-78))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p2 expected=%d actual=%d\n", (int)((int8_t)(-78)), (int)(p2));
        exit(1);
    }
    g_abi_checks++;
    if ((p3) != (200.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p3 expected=%.6f actual=%.6f\n", (double)(200.625000f), (double)(p3));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.a) != ((int64_t)(259903506776695107LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p4.a expected=%lld actual=%lld\n", (long long)((int64_t)(259903506776695107LL)), (long long)(p4.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p4.b) != ((uint64_t)(412548583373441872ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p4.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(412548583373441872ULL)), (unsigned long long)(p4.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p5) != ((int64_t)(-69288394036306621LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p5 expected=%lld actual=%lld\n", (long long)((int64_t)(-69288394036306621LL)), (long long)(p5));
        exit(1);
    }
    g_abi_checks++;
    if ((p6) != ((int32_t)(496014734))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p6 expected=%d actual=%d\n", (int)((int32_t)(496014734)), (int)(p6));
        exit(1);
    }
    g_abi_checks++;
    if ((p7) != ((int64_t)(208720732100521872LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p7 expected=%lld actual=%lld\n", (long long)((int64_t)(208720732100521872LL)), (long long)(p7));
        exit(1);
    }
    g_abi_checks++;
    if ((p8) != ((int64_t)(121902441411674737LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p8 expected=%lld actual=%lld\n", (long long)((int64_t)(121902441411674737LL)), (long long)(p8));
        exit(1);
    }
    g_abi_checks++;
    if ((p9) != ((uint16_t)(29996U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p9 expected=%u actual=%u\n", (unsigned int)((uint16_t)(29996U)), (unsigned int)(p9));
        exit(1);
    }
    g_abi_checks++;
    if ((p10) != ((int32_t)(-386403625))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p10 expected=%d actual=%d\n", (int)((int32_t)(-386403625)), (int)(p10));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.a) != (-20.10937500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p11.a expected=%.8f actual=%.8f\n", (double)(-20.10937500), (double)(p11.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p11.b) != (-24.62500000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p11.b expected=%.8f actual=%.8f\n", (double)(-24.62500000), (double)(p11.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p12) != ((uint16_t)(26534U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p12 expected=%u actual=%u\n", (unsigned int)((uint16_t)(26534U)), (unsigned int)(p12));
        exit(1);
    }
    g_abi_checks++;
    if ((p13) != ((uint8_t)(140U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p13 expected=%u actual=%u\n", (unsigned int)((uint8_t)(140U)), (unsigned int)(p13));
        exit(1);
    }
    g_abi_checks++;
    if ((p14) != ((uint16_t)(17661U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p14 expected=%u actual=%u\n", (unsigned int)((uint16_t)(17661U)), (unsigned int)(p14));
        exit(1);
    }
    g_abi_checks++;
    if ((p15) != (-53.51562500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p15 expected=%.8f actual=%.8f\n", (double)(-53.51562500), (double)(p15));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.a) != ((int64_t)(69186755409137701LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p16.a expected=%lld actual=%lld\n", (long long)((int64_t)(69186755409137701LL)), (long long)(p16.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p16.b) != ((uint64_t)(8711535533307703ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p16.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(8711535533307703ULL)), (unsigned long long)(p16.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p17) != (-708.00000000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=callee param=p17 expected=%.8f actual=%.8f\n", (double)(-708.00000000), (double)(p17));
        exit(1);
    }
    return 341.93750000;
}

static void abi_variadic_mix_check_copy(va_list ap_copy) {
    int64_t c_0 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_0) != ((int64_t)(139271150653251020LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_0 expected=%lld actual=%lld\n", (long long)((int64_t)(139271150653251020LL)), (long long)(c_0));
        exit(1);
    }
    const char *c_1 = va_arg(ap_copy, const char *);
    g_abi_checks++;
    if (!c_1 || strcmp(c_1, "vstr_7003_1") != 0) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_1 expected=vstr_7003_1 actual=%s\n", c_1 ? c_1 : "NULL");
        exit(1);
    }
    int32_t c_2 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_2) != ((int32_t)(253790330))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_2 expected=%d actual=%d\n", (int)((int32_t)(253790330)), (int)(c_2));
        exit(1);
    }
    int64_t c_3 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_3) != ((int64_t)(121669901333425794LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_3 expected=%lld actual=%lld\n", (long long)((int64_t)(121669901333425794LL)), (long long)(c_3));
        exit(1);
    }
    double c_4 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_4) != (450.06250000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_4 expected=%.8f actual=%.8f\n", (double)(450.06250000), (double)(c_4));
        exit(1);
    }
    double c_5 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_5) != (36.21875000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_5 expected=%.8f actual=%.8f\n", (double)(36.21875000), (double)(c_5));
        exit(1);
    }
    double c_6 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_6) != (68.87500000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_6 expected=%.8f actual=%.8f\n", (double)(68.87500000), (double)(c_6));
        exit(1);
    }
    int64_t c_7 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_7) != ((int64_t)(251646443365583367LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_7 expected=%lld actual=%lld\n", (long long)((int64_t)(251646443365583367LL)), (long long)(c_7));
        exit(1);
    }
    int32_t c_8 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_8) != ((int32_t)(623637306))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_8 expected=%d actual=%d\n", (int)((int32_t)(623637306)), (int)(c_8));
        exit(1);
    }
    double c_9 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_9) != (767.51562500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_9 expected=%.8f actual=%.8f\n", (double)(767.51562500), (double)(c_9));
        exit(1);
    }
    int32_t c_10 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_10) != ((int32_t)(257455121))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_10 expected=%d actual=%d\n", (int)((int32_t)(257455121)), (int)(c_10));
        exit(1);
    }
    double c_11 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_11) != (970.53125000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_11 expected=%.8f actual=%.8f\n", (double)(970.53125000), (double)(c_11));
        exit(1);
    }
    const char *c_12 = va_arg(ap_copy, const char *);
    g_abi_checks++;
    if (!c_12 || strcmp(c_12, "vstr_7003_12") != 0) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_12 expected=vstr_7003_12 actual=%s\n", c_12 ? c_12 : "NULL");
        exit(1);
    }
    int32_t c_13 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_13) != ((int32_t)(253102716))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_13 expected=%d actual=%d\n", (int)((int32_t)(253102716)), (int)(c_13));
        exit(1);
    }
    double c_14 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_14) != (-841.37500000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_14 expected=%.8f actual=%.8f\n", (double)(-841.37500000), (double)(c_14));
        exit(1);
    }
    int64_t c_15 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_15) != ((int64_t)(-230115331852158059LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_15 expected=%lld actual=%lld\n", (long long)((int64_t)(-230115331852158059LL)), (long long)(c_15));
        exit(1);
    }
    double c_16 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_16) != (-39.75000000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_16 expected=%.8f actual=%.8f\n", (double)(-39.75000000), (double)(c_16));
        exit(1);
    }
    double c_17 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_17) != (69.28125000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_17 expected=%.8f actual=%.8f\n", (double)(69.28125000), (double)(c_17));
        exit(1);
    }
    int64_t c_18 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_18) != ((int64_t)(-19498468216868244LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_18 expected=%lld actual=%lld\n", (long long)((int64_t)(-19498468216868244LL)), (long long)(c_18));
        exit(1);
    }
    double c_19 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_19) != (-283.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix_copy side=callee param=va_19 expected=%.8f actual=%.8f\n", (double)(-283.18750000), (double)(c_19));
        exit(1);
    }
}

int64_t abi_variadic_mix(const char *fmt, int32_t f_tag, double f_d0, int64_t f_q0, double f_d1, ...) {
    (void)fmt;
    g_abi_checks++;
    if ((f_tag) != ((int32_t)(276515096))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=f_tag expected=%d actual=%d\n", (int)((int32_t)(276515096)), (int)(f_tag));
        exit(1);
    }
    g_abi_checks++;
    if ((f_d0) != (870.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=f_d0 expected=%.8f actual=%.8f\n", (double)(870.18750000), (double)(f_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((f_q0) != ((int64_t)(125198521526195704LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=f_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(125198521526195704LL)), (long long)(f_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((f_d1) != (286.95312500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=f_d1 expected=%.8f actual=%.8f\n", (double)(286.95312500), (double)(f_d1));
        exit(1);
    }
    va_list ap, ap2;
    va_start(ap, f_d1);
    va_copy(ap2, ap);
    int64_t v_0 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_0) != ((int64_t)(139271150653251020LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_0 expected=%lld actual=%lld\n", (long long)((int64_t)(139271150653251020LL)), (long long)(v_0));
        exit(1);
    }
    const char *v_1 = va_arg(ap, const char *);
    g_abi_checks++;
    if (!v_1 || strcmp(v_1, "vstr_7003_1") != 0) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_1 expected=vstr_7003_1 actual=%s\n", v_1 ? v_1 : "NULL");
        exit(1);
    }
    int32_t v_2 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_2) != ((int32_t)(253790330))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_2 expected=%d actual=%d\n", (int)((int32_t)(253790330)), (int)(v_2));
        exit(1);
    }
    int64_t v_3 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_3) != ((int64_t)(121669901333425794LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_3 expected=%lld actual=%lld\n", (long long)((int64_t)(121669901333425794LL)), (long long)(v_3));
        exit(1);
    }
    double v_4 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_4) != (450.06250000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_4 expected=%.8f actual=%.8f\n", (double)(450.06250000), (double)(v_4));
        exit(1);
    }
    double v_5 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_5) != (36.21875000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_5 expected=%.8f actual=%.8f\n", (double)(36.21875000), (double)(v_5));
        exit(1);
    }
    double v_6 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_6) != (68.87500000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_6 expected=%.8f actual=%.8f\n", (double)(68.87500000), (double)(v_6));
        exit(1);
    }
    int64_t v_7 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_7) != ((int64_t)(251646443365583367LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_7 expected=%lld actual=%lld\n", (long long)((int64_t)(251646443365583367LL)), (long long)(v_7));
        exit(1);
    }
    int32_t v_8 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_8) != ((int32_t)(623637306))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_8 expected=%d actual=%d\n", (int)((int32_t)(623637306)), (int)(v_8));
        exit(1);
    }
    double v_9 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_9) != (767.51562500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_9 expected=%.8f actual=%.8f\n", (double)(767.51562500), (double)(v_9));
        exit(1);
    }
    int32_t v_10 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_10) != ((int32_t)(257455121))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_10 expected=%d actual=%d\n", (int)((int32_t)(257455121)), (int)(v_10));
        exit(1);
    }
    double v_11 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_11) != (970.53125000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_11 expected=%.8f actual=%.8f\n", (double)(970.53125000), (double)(v_11));
        exit(1);
    }
    const char *v_12 = va_arg(ap, const char *);
    g_abi_checks++;
    if (!v_12 || strcmp(v_12, "vstr_7003_12") != 0) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_12 expected=vstr_7003_12 actual=%s\n", v_12 ? v_12 : "NULL");
        exit(1);
    }
    int32_t v_13 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_13) != ((int32_t)(253102716))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_13 expected=%d actual=%d\n", (int)((int32_t)(253102716)), (int)(v_13));
        exit(1);
    }
    double v_14 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_14) != (-841.37500000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_14 expected=%.8f actual=%.8f\n", (double)(-841.37500000), (double)(v_14));
        exit(1);
    }
    int64_t v_15 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_15) != ((int64_t)(-230115331852158059LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_15 expected=%lld actual=%lld\n", (long long)((int64_t)(-230115331852158059LL)), (long long)(v_15));
        exit(1);
    }
    double v_16 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_16) != (-39.75000000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_16 expected=%.8f actual=%.8f\n", (double)(-39.75000000), (double)(v_16));
        exit(1);
    }
    double v_17 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_17) != (69.28125000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_17 expected=%.8f actual=%.8f\n", (double)(69.28125000), (double)(v_17));
        exit(1);
    }
    int64_t v_18 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_18) != ((int64_t)(-19498468216868244LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_18 expected=%lld actual=%lld\n", (long long)((int64_t)(-19498468216868244LL)), (long long)(v_18));
        exit(1);
    }
    double v_19 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_19) != (-283.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=callee param=va_19 expected=%.8f actual=%.8f\n", (double)(-283.18750000), (double)(v_19));
        exit(1);
    }
    abi_variadic_mix_check_copy(ap2);
    va_end(ap2);
    va_end(ap);
    return (int64_t)(-118102200812434038LL);
}

SCbMix abi_callback_dispatch(cb_small_fn cb1, cb_large_fn cb2, int32_t token, double scale) {
    g_abi_checks++;
    if ((token) != ((int32_t)(490308950))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=token expected=%d actual=%d\n", (int)((int32_t)(490308950)), (int)(token));
        exit(1);
    }
    g_abi_checks++;
    if ((scale) != (-335.28125000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=scale expected=%.8f actual=%.8f\n", (double)(-335.28125000), (double)(scale));
        exit(1);
    }
    SCbMix r1 = cb1((int32_t)(142001927), (SCbMix){ .a = 40.000000f, .i = (int32_t)(655457162), .b = -31.562500f, .c = -92.187500f }, -512.43750000, (SCbLarge){ .a = (int64_t)(-228027882418922635LL), .b = 523.64062500, .c = (uint32_t)(2055937360U), .d = 43.687500f, .e = (int16_t)(25611), .f = (int64_t)(201490248196778434LL) }, -87.125000f);
    g_abi_checks++;
    if ((r1.a) != (204.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=cb1_ret.a expected=%.6f actual=%.6f\n", (double)(204.250000f), (double)(r1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.i) != ((int32_t)(150252666))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=cb1_ret.i expected=%d actual=%d\n", (int)((int32_t)(150252666)), (int)(r1.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.b) != (160.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=cb1_ret.b expected=%.6f actual=%.6f\n", (double)(160.375000f), (double)(r1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.c) != (254.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=cb1_ret.c expected=%.6f actual=%.6f\n", (double)(254.750000f), (double)(r1.c));
        exit(1);
    }
    SCbLarge r2 = cb2((SCbLarge){ .a = (int64_t)(236163975366305745LL), .b = 229.29687500, .c = (uint32_t)(3328536943U), .d = -141.187500f, .e = (int16_t)(-20251), .f = (int64_t)(-287215386771245196LL) }, (int64_t)(-257230483010804451LL), (SCbMix){ .a = -110.062500f, .i = (int32_t)(857582787), .b = 226.062500f, .c = 13.375000f }, -869.64062500);
    g_abi_checks++;
    if ((r2.a) != ((int64_t)(65070696374744548LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=cb2_ret.a expected=%lld actual=%lld\n", (long long)((int64_t)(65070696374744548LL)), (long long)(r2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.b) != (262.95312500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=cb2_ret.b expected=%.8f actual=%.8f\n", (double)(262.95312500), (double)(r2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.c) != ((uint32_t)(3360401939U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=cb2_ret.c expected=%u actual=%u\n", (unsigned int)((uint32_t)(3360401939U)), (unsigned int)(r2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.d) != (107.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=cb2_ret.d expected=%.6f actual=%.6f\n", (double)(107.687500f), (double)(r2.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.e) != ((int16_t)(-19779))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=cb2_ret.e expected=%d actual=%d\n", (int)((int16_t)(-19779)), (int)(r2.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.f) != ((int64_t)(-245352624909500628LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=callee param=cb2_ret.f expected=%lld actual=%lld\n", (long long)((int64_t)(-245352624909500628LL)), (long long)(r2.f));
        exit(1);
    }
    return (SCbMix){ .a = -177.812500f, .i = (int32_t)(-721955506), .b = -183.375000f, .c = -246.937500f };
}

