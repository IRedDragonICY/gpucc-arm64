/* Auto-generated ABI caller (seed=1001) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SInt r = abi_small_0((int32_t)(-368570821), (SInt){ .a = (int16_t)(-15857), .b = (int8_t)(-117), .c = (uint16_t)(16757U) }, -915.71875000, (SSse){ .a = -41.500000f, .b = -229.000000f, .c = 187.125000f }, -37.562500f, (SMixA){ .i = (int32_t)(-858046732), .f = -188.000000f, .d = 743.48437500 }, (int64_t)(111854803135193186LL), (SMixB){ .x = (int16_t)(-20120), .y = (uint16_t)(39182U), .z = 240.000000f, .w = -209.375000f });
    g_abi_checks++;
    if ((r.a) != ((int16_t)(-17663))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=caller param=ret.a expected=%d actual=%d\n", (int)((int16_t)(-17663)), (int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((int8_t)(93))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((int8_t)(93)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((uint16_t)(11819U))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_0 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)((uint16_t)(11819U)), (unsigned int)(r.c));
        exit(1);
    }
    }
    { SSse r = abi_small_1((int32_t)(-299355051), (SSse){ .a = 255.750000f, .b = 224.750000f, .c = 166.312500f }, 135.35937500, (SMixA){ .i = (int32_t)(-748397852), .f = -87.312500f, .d = -456.67187500 }, -36.875000f, (SMixB){ .x = (int16_t)(15973), .y = (uint16_t)(57533U), .z = 18.375000f, .w = -43.062500f }, (int64_t)(-150249269422667925LL), (SInt){ .a = (int16_t)(-5802), .b = (int8_t)(-61), .c = (uint16_t)(47569U) });
    g_abi_checks++;
    if ((r.a) != (-238.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(-238.875000f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-174.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(-174.562500f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (35.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_1 side=caller param=ret.c expected=%.6f actual=%.6f\n", (double)(35.187500f), (double)(r.c));
        exit(1);
    }
    }
    { SMixA r = abi_small_2((int32_t)(-897557949), (SMixA){ .i = (int32_t)(72660591), .f = -98.500000f, .d = 882.67187500 }, -599.53125000, (SMixB){ .x = (int16_t)(19489), .y = (uint16_t)(32168U), .z = -180.812500f, .w = 196.812500f }, -54.375000f, (SInt){ .a = (int16_t)(-19639), .b = (int8_t)(63), .c = (uint16_t)(60595U) }, (int64_t)(-135495105189941563LL), (SSse){ .a = -224.625000f, .b = 186.625000f, .c = 64.500000f });
    g_abi_checks++;
    if ((r.i) != ((int32_t)(146908256))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=caller param=ret.i expected=%d actual=%d\n", (int)((int32_t)(146908256)), (int)(r.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (-235.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(-235.937500f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (-332.28125000)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_2 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(-332.28125000), (double)(r.d));
        exit(1);
    }
    }
    { SMixB r = abi_small_3((int32_t)(-557679138), (SMixB){ .x = (int16_t)(-24596), .y = (uint16_t)(23138U), .z = 131.500000f, .w = 171.500000f }, -652.53125000, (SInt){ .a = (int16_t)(-17354), .b = (int8_t)(2), .c = (uint16_t)(60832U) }, 184.187500f, (SSse){ .a = -44.750000f, .b = 178.625000f, .c = -38.750000f }, (int64_t)(-264281001176748816LL), (SMixA){ .i = (int32_t)(365392720), .f = 73.062500f, .d = -341.70312500 });
    g_abi_checks++;
    if ((r.x) != ((int16_t)(-10468))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=caller param=ret.x expected=%d actual=%d\n", (int)((int16_t)(-10468)), (int)(r.x));
        exit(1);
    }
    g_abi_checks++;
    if ((r.y) != ((uint16_t)(18321U))) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=caller param=ret.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(18321U)), (unsigned int)(r.y));
        exit(1);
    }
    g_abi_checks++;
    if ((r.z) != (-135.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=caller param=ret.z expected=%.6f actual=%.6f\n", (double)(-135.125000f), (double)(r.z));
        exit(1);
    }
    g_abi_checks++;
    if ((r.w) != (-226.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=1001 func=abi_small_3 side=caller param=ret.w expected=%.6f actual=%.6f\n", (double)(-226.437500f), (double)(r.w));
        exit(1);
    }
    }
    printf("ABI_OK seed=1001 checks=%d\n", g_abi_checks);
    return 0;
}
