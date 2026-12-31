/* Auto-generated ABI callee (seed=6001) */
#include "abi_common.h"

SCbMix abi_callback_dispatch(cb_small_fn cb1, cb_large_fn cb2, int32_t token, double scale) {
    g_abi_checks++;
    if ((token) != ((int32_t)(969530434))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=abi_callback_dispatch side=callee param=token expected=%d actual=%d\n", (int)((int32_t)(969530434)), (int)(token));
        exit(1);
    }
    g_abi_checks++;
    if ((scale) != (-116.51562500)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=abi_callback_dispatch side=callee param=scale expected=%.8f actual=%.8f\n", (double)(-116.51562500), (double)(scale));
        exit(1);
    }
    SCbMix r1 = cb1((int32_t)(118331578), (SCbMix){ .b = (uint8_t)(231U), .f = 93.000000f, .d = -833.23437500 }, 120.10937500, (SCbLarge){ .a = (uint64_t)(823858925537705946ULL), .b = (uint64_t)(1055484929301611278ULL), .c = (uint8_t)(44U) }, -139.437500f);
    g_abi_checks++;
    if ((r1.b) != ((uint8_t)(167U))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=abi_callback_dispatch side=callee param=cb1_ret.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(167U)), (unsigned int)(r1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.f) != (216.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=abi_callback_dispatch side=callee param=cb1_ret.f expected=%.6f actual=%.6f\n", (double)(216.875000f), (double)(r1.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.d) != (282.78125000)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=abi_callback_dispatch side=callee param=cb1_ret.d expected=%.8f actual=%.8f\n", (double)(282.78125000), (double)(r1.d));
        exit(1);
    }
    SCbLarge r2 = cb2((SCbLarge){ .a = (uint64_t)(81269691966798775ULL), .b = (uint64_t)(911050641225466680ULL), .c = (uint8_t)(153U) }, (int64_t)(190567250847844579LL), (SCbMix){ .b = (uint8_t)(125U), .f = -26.625000f, .d = -969.12500000 }, 641.64062500);
    g_abi_checks++;
    if ((r2.a) != ((uint64_t)(890586373624069359ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=abi_callback_dispatch side=callee param=cb2_ret.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(890586373624069359ULL)), (unsigned long long)(r2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.b) != ((uint64_t)(1142655251458620047ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=abi_callback_dispatch side=callee param=cb2_ret.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(1142655251458620047ULL)), (unsigned long long)(r2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.c) != ((uint8_t)(220U))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=abi_callback_dispatch side=callee param=cb2_ret.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(220U)), (unsigned int)(r2.c));
        exit(1);
    }
    return (SCbMix){ .b = (uint8_t)(242U), .f = 92.750000f, .d = -979.10937500 };
}

