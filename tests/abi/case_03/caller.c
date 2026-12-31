/* Auto-generated ABI caller (seed=1003) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SInt r = abi_small_0((int32_t)(-897347723), (SInt){ .a = (int8_t)(-58), .b = (uint8_t)(200U), .c = (int8_t)(-82) }, -196.48437500, (SSse){ .a = 194.937500f }, 77.250000f, (SMixA){ .a = -149.812500f, .b = 181.062500f, .q = (int64_t)(44013051846092062LL) }, (int64_t)(31579312651923689LL), (SMixB){ .d = -965.68750000, .c = (int8_t)(-81), .s = (int16_t)(13132) });
    g_abi_checks++;
    if ((r.a) != ((int8_t)(-65))) {
        fprintf(stderr, "ABI_FAIL seed=1003 func=abi_small_0 side=caller param=ret.a expected=%d actual=%d\n", (int)((int8_t)(-65)), (int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((uint8_t)(24U))) {
        fprintf(stderr, "ABI_FAIL seed=1003 func=abi_small_0 side=caller param=ret.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(24U)), (unsigned int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((int8_t)(-43))) {
        fprintf(stderr, "ABI_FAIL seed=1003 func=abi_small_0 side=caller param=ret.c expected=%d actual=%d\n", (int)((int8_t)(-43)), (int)(r.c));
        exit(1);
    }
    }
    { SSse r = abi_small_1((int32_t)(-89652767), (SSse){ .a = -115.312500f }, -825.39062500, (SMixA){ .a = -61.562500f, .b = 116.812500f, .q = (int64_t)(-69765415465016812LL) }, -21.187500f, (SMixB){ .d = -197.09375000, .c = (int8_t)(-87), .s = (int16_t)(19662) }, (int64_t)(63074244179462579LL), (SInt){ .a = (int8_t)(10), .b = (uint8_t)(115U), .c = (int8_t)(-114) });
    g_abi_checks++;
    if ((r.a) != (-59.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1003 func=abi_small_1 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(-59.500000f), (double)(r.a));
        exit(1);
    }
    }
    { SMixA r = abi_small_2((int32_t)(242419594), (SMixA){ .a = 171.375000f, .b = -146.250000f, .q = (int64_t)(-16344522178560719LL) }, 590.09375000, (SMixB){ .d = 457.09375000, .c = (int8_t)(59), .s = (int16_t)(5282) }, 208.812500f, (SInt){ .a = (int8_t)(-109), .b = (uint8_t)(34U), .c = (int8_t)(11) }, (int64_t)(223278892581065687LL), (SSse){ .a = 31.187500f });
    g_abi_checks++;
    if ((r.a) != (-173.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=1003 func=abi_small_2 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(-173.562500f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (18.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=1003 func=abi_small_2 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(18.375000f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.q) != ((int64_t)(-250967247759510159LL))) {
        fprintf(stderr, "ABI_FAIL seed=1003 func=abi_small_2 side=caller param=ret.q expected=%lld actual=%lld\n", (long long)((int64_t)(-250967247759510159LL)), (long long)(r.q));
        exit(1);
    }
    }
    { SMixB r = abi_small_3((int32_t)(608661628), (SMixB){ .d = 454.32812500, .c = (int8_t)(94), .s = (int16_t)(4521) }, 1016.68750000, (SInt){ .a = (int8_t)(94), .b = (uint8_t)(189U), .c = (int8_t)(69) }, 50.687500f, (SSse){ .a = -77.750000f }, (int64_t)(-170498770178471908LL), (SMixA){ .a = 133.937500f, .b = -227.125000f, .q = (int64_t)(-104192816308846123LL) });
    g_abi_checks++;
    if ((r.d) != (-511.84375000)) {
        fprintf(stderr, "ABI_FAIL seed=1003 func=abi_small_3 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(-511.84375000), (double)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((int8_t)(-17))) {
        fprintf(stderr, "ABI_FAIL seed=1003 func=abi_small_3 side=caller param=ret.c expected=%d actual=%d\n", (int)((int8_t)(-17)), (int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.s) != ((int16_t)(-13446))) {
        fprintf(stderr, "ABI_FAIL seed=1003 func=abi_small_3 side=caller param=ret.s expected=%d actual=%d\n", (int)((int16_t)(-13446)), (int)(r.s));
        exit(1);
    }
    }
    printf("ABI_OK seed=1003 checks=%d\n", g_abi_checks);
    return 0;
}
