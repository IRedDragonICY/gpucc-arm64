/* Auto-generated ABI caller (seed=1002) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SInt r = abi_small_0((int32_t)(583985680), (SInt){ .a = (int32_t)(-123772767), .b = (int32_t)(685860802), .c = (int16_t)(4681), .d = (int8_t)(-68) }, 534.68750000, (SSse){ .a = -408.87500000 }, 19.375000f, (SMixA){ .a = -148.187500f, .i = (int32_t)(462137042), .b = -162.375000f, .c = -49.500000f }, (int64_t)(-213151885850228051LL), (SMixB){ .a = 28.937500f, .b = 202.687500f, .q = (int64_t)(121189446286418551LL) });
    g_abi_checks++;
    if ((r.a) != ((int32_t)(-426135740))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=caller param=ret.a expected=%d actual=%d\n", (int)((int32_t)(-426135740)), (int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((int32_t)(-756602589))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((int32_t)(-756602589)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((int16_t)(11206))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=caller param=ret.c expected=%d actual=%d\n", (int)((int16_t)(11206)), (int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((int8_t)(100))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=caller param=ret.d expected=%d actual=%d\n", (int)((int8_t)(100)), (int)(r.d));
        exit(1);
    }
    }
    { SSse r = abi_small_1((int32_t)(973069233), (SSse){ .a = 180.98437500 }, 763.14062500, (SMixA){ .a = 221.250000f, .i = (int32_t)(701256071), .b = -125.062500f, .c = 86.437500f }, -112.312500f, (SMixB){ .a = -215.562500f, .b = -141.625000f, .q = (int64_t)(-151901064441965928LL) }, (int64_t)(157014497119202382LL), (SInt){ .a = (int32_t)(91539334), .b = (int32_t)(867029685), .c = (int16_t)(-14275), .d = (int8_t)(109) });
    g_abi_checks++;
    if ((r.a) != (400.15625000)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=caller param=ret.a expected=%.8f actual=%.8f\n", (double)(400.15625000), (double)(r.a));
        exit(1);
    }
    }
    { SMixA r = abi_small_2((int32_t)(737447392), (SMixA){ .a = 181.437500f, .i = (int32_t)(873624979), .b = -138.562500f, .c = 181.000000f }, 358.53125000, (SMixB){ .a = 214.625000f, .b = 142.937500f, .q = (int64_t)(143792884538861370LL) }, 43.937500f, (SInt){ .a = (int32_t)(-372937015), .b = (int32_t)(-840356422), .c = (int16_t)(4546), .d = (int8_t)(101) }, (int64_t)(175304558706969799LL), (SSse){ .a = 111.89062500 });
    g_abi_checks++;
    if ((r.a) != (148.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(148.500000f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.i) != ((int32_t)(434591127))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=caller param=ret.i expected=%d actual=%d\n", (int)((int32_t)(434591127)), (int)(r.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (230.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(230.625000f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (-132.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=caller param=ret.c expected=%.6f actual=%.6f\n", (double)(-132.125000f), (double)(r.c));
        exit(1);
    }
    }
    { SMixB r = abi_small_3((int32_t)(412311357), (SMixB){ .a = -29.562500f, .b = -136.312500f, .q = (int64_t)(-121005605095958400LL) }, -610.75000000, (SInt){ .a = (int32_t)(-979267848), .b = (int32_t)(-189566823), .c = (int16_t)(28562), .d = (int8_t)(-22) }, -149.500000f, (SSse){ .a = -790.54687500 }, (int64_t)(-98539079753759562LL), (SMixA){ .a = 243.750000f, .i = (int32_t)(355468484), .b = 156.250000f, .c = 111.875000f });
    g_abi_checks++;
    if ((r.a) != (-158.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(-158.250000f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-181.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(-181.687500f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.q) != ((int64_t)(-254278504485626569LL))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=caller param=ret.q expected=%lld actual=%lld\n", (long long)((int64_t)(-254278504485626569LL)), (long long)(r.q));
        exit(1);
    }
    }
    printf("ABI_OK seed=1002 checks=%d\n", g_abi_checks);
    return 0;
}
