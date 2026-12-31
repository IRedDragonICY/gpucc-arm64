/* Auto-generated ABI callee (seed=6004) */
#include "abi_common.h"

SCbMix abi_callback_dispatch(cb_small_fn cb1, cb_large_fn cb2, int32_t token, double scale) {
    g_abi_checks++;
    if ((token) != ((int32_t)(-684737278))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=token expected=%d actual=%d\n", (int)((int32_t)(-684737278)), (int)(token));
        exit(1);
    }
    g_abi_checks++;
    if ((scale) != (-474.62500000)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=scale expected=%.8f actual=%.8f\n", (double)(-474.62500000), (double)(scale));
        exit(1);
    }
    SCbMix r1 = cb1((int32_t)(435711811), (SCbMix){ .a = 17.875000f, .i = (int32_t)(487206429), .b = -209.250000f, .c = -241.625000f }, 656.26562500, (SCbLarge){ .a = (uint64_t)(580462120965174464ULL), .b = -206.62500000, .c = (int64_t)(-58185028038721102LL), .d = 471.17187500, .e = (uint64_t)(109240431818539487ULL), .f = -327.51562500, .g = (int32_t)(199024722), .h = 35.062500f, .k = (int64_t)(-30290039153294772LL) }, -56.750000f);
    g_abi_checks++;
    if ((r1.a) != (-124.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb1_ret.a expected=%.6f actual=%.6f\n", (double)(-124.125000f), (double)(r1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.i) != ((int32_t)(295179289))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb1_ret.i expected=%d actual=%d\n", (int)((int32_t)(295179289)), (int)(r1.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.b) != (45.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb1_ret.b expected=%.6f actual=%.6f\n", (double)(45.875000f), (double)(r1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.c) != (-42.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb1_ret.c expected=%.6f actual=%.6f\n", (double)(-42.062500f), (double)(r1.c));
        exit(1);
    }
    SCbLarge r2 = cb2((SCbLarge){ .a = (uint64_t)(739771173028653513ULL), .b = -822.12500000, .c = (int64_t)(-55449453794018063LL), .d = 332.34375000, .e = (uint64_t)(777030310132398910ULL), .f = -647.78125000, .g = (int32_t)(607293409), .h = 81.437500f, .k = (int64_t)(180810661014243390LL) }, (int64_t)(242114049601897544LL), (SCbMix){ .a = -167.187500f, .i = (int32_t)(788859950), .b = 206.875000f, .c = -72.250000f }, 161.59375000);
    g_abi_checks++;
    if ((r2.a) != ((uint64_t)(139179183782399870ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb2_ret.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(139179183782399870ULL)), (unsigned long long)(r2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.b) != (117.03125000)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb2_ret.b expected=%.8f actual=%.8f\n", (double)(117.03125000), (double)(r2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.c) != ((int64_t)(-234811109305095491LL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb2_ret.c expected=%lld actual=%lld\n", (long long)((int64_t)(-234811109305095491LL)), (long long)(r2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.d) != (59.07812500)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb2_ret.d expected=%.8f actual=%.8f\n", (double)(59.07812500), (double)(r2.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.e) != ((uint64_t)(481860213303971839ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb2_ret.e expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(481860213303971839ULL)), (unsigned long long)(r2.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.f) != (610.71875000)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb2_ret.f expected=%.8f actual=%.8f\n", (double)(610.71875000), (double)(r2.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.g) != ((int32_t)(-465666053))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb2_ret.g expected=%d actual=%d\n", (int)((int32_t)(-465666053)), (int)(r2.g));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.h) != (12.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb2_ret.h expected=%.6f actual=%.6f\n", (double)(12.562500f), (double)(r2.h));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.k) != ((int64_t)(-68896663337629798LL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=callee param=cb2_ret.k expected=%lld actual=%lld\n", (long long)((int64_t)(-68896663337629798LL)), (long long)(r2.k));
        exit(1);
    }
    return (SCbMix){ .a = 220.937500f, .i = (int32_t)(-509135380), .b = -255.312500f, .c = 120.000000f };
}

