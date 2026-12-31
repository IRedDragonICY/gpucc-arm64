/* Auto-generated ABI callee (seed=6003) */
#include "abi_common.h"

SCbMix abi_callback_dispatch(cb_small_fn cb1, cb_large_fn cb2, int32_t token, double scale) {
    g_abi_checks++;
    if ((token) != ((int32_t)(-915176473))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=token expected=%d actual=%d\n", (int)((int32_t)(-915176473)), (int)(token));
        exit(1);
    }
    g_abi_checks++;
    if ((scale) != (449.92187500)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=scale expected=%.8f actual=%.8f\n", (double)(449.92187500), (double)(scale));
        exit(1);
    }
    SCbMix r1 = cb1((int32_t)(-578530648), (SCbMix){ .d = -693.57812500, .i = (int32_t)(-98793830), .f = -47.562500f }, -132.45312500, (SCbLarge){ .a = (int64_t)(-8905120227295791LL), .b = 853.93750000, .c = (int64_t)(-225402276967406525LL), .d = -94.03125000, .e = (uint32_t)(2138031130U), .f = 23.625000f, .g = (int64_t)(-171696741833350072LL), .h = (uint64_t)(763134643477996086ULL) }, -212.625000f);
    g_abi_checks++;
    if ((r1.d) != (932.57812500)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=cb1_ret.d expected=%.8f actual=%.8f\n", (double)(932.57812500), (double)(r1.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.i) != ((int32_t)(714547713))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=cb1_ret.i expected=%d actual=%d\n", (int)((int32_t)(714547713)), (int)(r1.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r1.f) != (204.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=cb1_ret.f expected=%.6f actual=%.6f\n", (double)(204.312500f), (double)(r1.f));
        exit(1);
    }
    SCbLarge r2 = cb2((SCbLarge){ .a = (int64_t)(62315703734988818LL), .b = -426.92187500, .c = (int64_t)(120820626290054535LL), .d = 867.25000000, .e = (uint32_t)(1851782128U), .f = 59.187500f, .g = (int64_t)(-213243904454231091LL), .h = (uint64_t)(883019665681019369ULL) }, (int64_t)(-228968641562565132LL), (SCbMix){ .d = 720.20312500, .i = (int32_t)(-870220547), .f = -166.687500f }, -166.64062500);
    g_abi_checks++;
    if ((r2.a) != ((int64_t)(178284142461240280LL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=cb2_ret.a expected=%lld actual=%lld\n", (long long)((int64_t)(178284142461240280LL)), (long long)(r2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.b) != (563.35937500)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=cb2_ret.b expected=%.8f actual=%.8f\n", (double)(563.35937500), (double)(r2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.c) != ((int64_t)(53534332855963617LL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=cb2_ret.c expected=%lld actual=%lld\n", (long long)((int64_t)(53534332855963617LL)), (long long)(r2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.d) != (901.92187500)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=cb2_ret.d expected=%.8f actual=%.8f\n", (double)(901.92187500), (double)(r2.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.e) != ((uint32_t)(2231050241U))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=cb2_ret.e expected=%u actual=%u\n", (unsigned int)((uint32_t)(2231050241U)), (unsigned int)(r2.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.f) != (160.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=cb2_ret.f expected=%.6f actual=%.6f\n", (double)(160.000000f), (double)(r2.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.g) != ((int64_t)(45804708659057537LL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=cb2_ret.g expected=%lld actual=%lld\n", (long long)((int64_t)(45804708659057537LL)), (long long)(r2.g));
        exit(1);
    }
    g_abi_checks++;
    if ((r2.h) != ((uint64_t)(474027689580293827ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=callee param=cb2_ret.h expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(474027689580293827ULL)), (unsigned long long)(r2.h));
        exit(1);
    }
    return (SCbMix){ .d = -481.68750000, .i = (int32_t)(541346420), .f = -41.375000f };
}

