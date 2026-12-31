/* Auto-generated ABI callee (seed=6002) */
#include "abi_common.h"

SCbMix abi_callback_dispatch(cb_small_fn cb1, cb_large_fn cb2, int32_t token, double scale) {
    g_abi_checks++;
    if ((token) != ((int32_t)(966639435))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=token expected=%d actual=%d\n", (int)((int32_t)(966639435)), (int)(token));
        exit(1);
    }
    g_abi_checks++;
    if ((scale) != (1014.06250000)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=scale expected=%.8f actual=%.8f\n", (double)(1014.06250000), (double)(scale));
        exit(1);
    }
    SCbMix r1 = cb1((int32_t)(84513327), (SCbMix){ .b = (uint8_t)(23U), .f = -24.125000f, .d = -611.32812500 }, -245.98437500, (SCbLarge){ .a = (uint64_t)(994060149023002997ULL), .b = 58.71875000, .c = (int64_t)(-285669815889852759LL), .d = -276.14062500, .e = (uint64_t)(733198740927487676ULL), .f = 253.14062500, .g = (int32_t)(-672452673), .h = -57.562500f, .k = (int64_t)(-128323306952405608LL) }, -41.312500f);
    g_abi_checks++;
    if ((r1.b) != ((uint8_t)(142U))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb1_ret.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(142U)), (unsigned int)(r1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.f) != (84.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb1_ret.f expected=%.6f actual=%.6f\n", (double)(84.250000f), (double)(r1.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.d) != (91.23437500)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb1_ret.d expected=%.8f actual=%.8f\n", (double)(91.23437500), (double)(r1.d));
        exit(1);
    }
    SCbLarge r2 = cb2((SCbLarge){ .a = (uint64_t)(1066296030532309080ULL), .b = 835.90625000, .c = (int64_t)(-284043623816081974LL), .d = 582.46875000, .e = (uint64_t)(666324991825650567ULL), .f = -896.96875000, .g = (int32_t)(-292804772), .h = -99.937500f, .k = (int64_t)(8387466473216377LL) }, (int64_t)(-34305353460907543LL), (SCbMix){ .b = (uint8_t)(51U), .f = 167.312500f, .d = -737.17187500 }, 526.87500000);
    g_abi_checks++;
    if ((r2.a) != ((uint64_t)(349854350838062772ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb2_ret.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(349854350838062772ULL)), (unsigned long long)(r2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.b) != (458.98437500)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb2_ret.b expected=%.8f actual=%.8f\n", (double)(458.98437500), (double)(r2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.c) != ((int64_t)(80557808770324481LL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb2_ret.c expected=%lld actual=%lld\n", (long long)((int64_t)(80557808770324481LL)), (long long)(r2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.d) != (618.28125000)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb2_ret.d expected=%.8f actual=%.8f\n", (double)(618.28125000), (double)(r2.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.e) != ((uint64_t)(871336996184301459ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb2_ret.e expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(871336996184301459ULL)), (unsigned long long)(r2.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.f) != (888.20312500)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb2_ret.f expected=%.8f actual=%.8f\n", (double)(888.20312500), (double)(r2.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.g) != ((int32_t)(390364991))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb2_ret.g expected=%d actual=%d\n", (int)((int32_t)(390364991)), (int)(r2.g));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.h) != (40.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb2_ret.h expected=%.6f actual=%.6f\n", (double)(40.937500f), (double)(r2.h));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.k) != ((int64_t)(-100024683617979354LL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=callee param=cb2_ret.k expected=%lld actual=%lld\n", (long long)((int64_t)(-100024683617979354LL)), (long long)(r2.k));
        exit(1);
    }
    return (SCbMix){ .b = (uint8_t)(91U), .f = -72.562500f, .d = -527.46875000 };
}

