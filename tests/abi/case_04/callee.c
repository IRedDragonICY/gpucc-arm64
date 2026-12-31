/* Auto-generated ABI callee (seed=1004) */
#include "abi_common.h"

SInt abi_small_0(int32_t p_i0, SInt p_s0, double p_d0, SSse p_s1, float p_f0, SMixA p_s2, int64_t p_q0, SMixB p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(-227528344))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(-227528344)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.a) != ((int32_t)(-412933645))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s0.a expected=%d actual=%d\n", (int)((int32_t)(-412933645)), (int)(p_s0.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.b) != ((int16_t)(20778))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s0.b expected=%d actual=%d\n", (int)((int16_t)(20778)), (int)(p_s0.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.c) != ((uint8_t)(22U))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s0.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(22U)), (unsigned int)(p_s0.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.d) != ((_Bool)1)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s0.d expected=%d actual=%d\n", (int)((_Bool)1), (int)(p_s0.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (133.48437500)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(133.48437500), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.a) != (-224.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s1.a expected=%.6f actual=%.6f\n", (double)(-224.750000f), (double)(p_s1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (-117.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(-117.437500f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.x) != ((int16_t)(-20874))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s2.x expected=%d actual=%d\n", (int)((int16_t)(-20874)), (int)(p_s2.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.y) != ((uint16_t)(17510U))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s2.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(17510U)), (unsigned int)(p_s2.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.z) != (-6.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s2.z expected=%.6f actual=%.6f\n", (double)(-6.437500f), (double)(p_s2.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.w) != (-46.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s2.w expected=%.6f actual=%.6f\n", (double)(-46.437500f), (double)(p_s2.w));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(-45293797144630347LL))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(-45293797144630347LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.a) != (255.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s3.a expected=%.6f actual=%.6f\n", (double)(255.812500f), (double)(p_s3.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.b) != (249.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s3.b expected=%.6f actual=%.6f\n", (double)(249.375000f), (double)(p_s3.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.q) != ((int64_t)(204795534146515216LL))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=callee param=p_s3.q expected=%lld actual=%lld\n", (long long)((int64_t)(204795534146515216LL)), (long long)(p_s3.q));
        exit(1);
    }
    return (SInt){ .a = (int32_t)(921131301), .b = (int16_t)(213), .c = (uint8_t)(36U), .d = (_Bool)0 };
}

SSse abi_small_1(int32_t p_i0, SSse p_s0, double p_d0, SMixA p_s1, float p_f0, SMixB p_s2, int64_t p_q0, SInt p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(-376210466))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(-376210466)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.a) != (65.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s0.a expected=%.6f actual=%.6f\n", (double)(65.625000f), (double)(p_s0.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (189.57812500)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(189.57812500), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.x) != ((int16_t)(17933))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s1.x expected=%d actual=%d\n", (int)((int16_t)(17933)), (int)(p_s1.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.y) != ((uint16_t)(20549U))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s1.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(20549U)), (unsigned int)(p_s1.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.z) != (50.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s1.z expected=%.6f actual=%.6f\n", (double)(50.437500f), (double)(p_s1.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.w) != (-111.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s1.w expected=%.6f actual=%.6f\n", (double)(-111.500000f), (double)(p_s1.w));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (-194.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(-194.625000f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.a) != (-216.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s2.a expected=%.6f actual=%.6f\n", (double)(-216.875000f), (double)(p_s2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.b) != (75.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s2.b expected=%.6f actual=%.6f\n", (double)(75.875000f), (double)(p_s2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.q) != ((int64_t)(39039971866107149LL))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s2.q expected=%lld actual=%lld\n", (long long)((int64_t)(39039971866107149LL)), (long long)(p_s2.q));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(-172944384249371132LL))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(-172944384249371132LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.a) != ((int32_t)(-271504990))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s3.a expected=%d actual=%d\n", (int)((int32_t)(-271504990)), (int)(p_s3.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.b) != ((int16_t)(24327))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s3.b expected=%d actual=%d\n", (int)((int16_t)(24327)), (int)(p_s3.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.c) != ((uint8_t)(8U))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s3.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(8U)), (unsigned int)(p_s3.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.d) != ((_Bool)1)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=callee param=p_s3.d expected=%d actual=%d\n", (int)((_Bool)1), (int)(p_s3.d));
        exit(1);
    }
    return (SSse){ .a = 105.000000f };
}

SMixA abi_small_2(int32_t p_i0, SMixA p_s0, double p_d0, SMixB p_s1, float p_f0, SInt p_s2, int64_t p_q0, SSse p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(-771830005))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(-771830005)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.x) != ((int16_t)(18314))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s0.x expected=%d actual=%d\n", (int)((int16_t)(18314)), (int)(p_s0.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.y) != ((uint16_t)(39638U))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s0.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(39638U)), (unsigned int)(p_s0.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.z) != (49.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s0.z expected=%.6f actual=%.6f\n", (double)(49.500000f), (double)(p_s0.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.w) != (-169.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s0.w expected=%.6f actual=%.6f\n", (double)(-169.937500f), (double)(p_s0.w));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (-617.81250000)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(-617.81250000), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.a) != (-225.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s1.a expected=%.6f actual=%.6f\n", (double)(-225.312500f), (double)(p_s1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.b) != (-72.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s1.b expected=%.6f actual=%.6f\n", (double)(-72.312500f), (double)(p_s1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.q) != ((int64_t)(-5842181420545552LL))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s1.q expected=%lld actual=%lld\n", (long long)((int64_t)(-5842181420545552LL)), (long long)(p_s1.q));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (209.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(209.562500f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.a) != ((int32_t)(-70578459))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s2.a expected=%d actual=%d\n", (int)((int32_t)(-70578459)), (int)(p_s2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.b) != ((int16_t)(28880))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s2.b expected=%d actual=%d\n", (int)((int16_t)(28880)), (int)(p_s2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.c) != ((uint8_t)(115U))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s2.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(115U)), (unsigned int)(p_s2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.d) != ((_Bool)0)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s2.d expected=%d actual=%d\n", (int)((_Bool)0), (int)(p_s2.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(-115351833800996568LL))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(-115351833800996568LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.a) != (75.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=callee param=p_s3.a expected=%.6f actual=%.6f\n", (double)(75.437500f), (double)(p_s3.a));
        exit(1);
    }
    return (SMixA){ .x = (int16_t)(-236), .y = (uint16_t)(51465U), .z = -49.937500f, .w = -86.937500f };
}

SMixB abi_small_3(int32_t p_i0, SMixB p_s0, double p_d0, SInt p_s1, float p_f0, SSse p_s2, int64_t p_q0, SMixA p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(768889915))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(768889915)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.a) != (244.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s0.a expected=%.6f actual=%.6f\n", (double)(244.250000f), (double)(p_s0.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.b) != (95.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s0.b expected=%.6f actual=%.6f\n", (double)(95.312500f), (double)(p_s0.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.q) != ((int64_t)(-59122807701208618LL))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s0.q expected=%lld actual=%lld\n", (long long)((int64_t)(-59122807701208618LL)), (long long)(p_s0.q));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (-180.76562500)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(-180.76562500), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.a) != ((int32_t)(909342850))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s1.a expected=%d actual=%d\n", (int)((int32_t)(909342850)), (int)(p_s1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.b) != ((int16_t)(-15655))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s1.b expected=%d actual=%d\n", (int)((int16_t)(-15655)), (int)(p_s1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.c) != ((uint8_t)(4U))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s1.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(4U)), (unsigned int)(p_s1.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.d) != ((_Bool)1)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s1.d expected=%d actual=%d\n", (int)((_Bool)1), (int)(p_s1.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (-189.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(-189.562500f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.a) != (254.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s2.a expected=%.6f actual=%.6f\n", (double)(254.812500f), (double)(p_s2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(209490055088332783LL))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(209490055088332783LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.x) != ((int16_t)(27030))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s3.x expected=%d actual=%d\n", (int)((int16_t)(27030)), (int)(p_s3.x));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.y) != ((uint16_t)(52911U))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s3.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(52911U)), (unsigned int)(p_s3.y));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.z) != (-211.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s3.z expected=%.6f actual=%.6f\n", (double)(-211.062500f), (double)(p_s3.z));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.w) != (218.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=callee param=p_s3.w expected=%.6f actual=%.6f\n", (double)(218.562500f), (double)(p_s3.w));
        exit(1);
    }
    return (SMixB){ .a = -131.125000f, .b = 198.937500f, .q = (int64_t)(137473885528816122LL) };
}

