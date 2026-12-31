/* Auto-generated ABI caller (seed=6003) */
#include "abi_common.h"

int g_abi_checks = 0;

static SCbMix cb1_impl(int32_t a, SCbMix m, double d, SCbLarge l, float f) {
    g_abi_checks++;
    if ((a) != ((int32_t)(-578530648))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=a expected=%d actual=%d\n", (int)((int32_t)(-578530648)), (int)(a));
        exit(1);
    }
    g_abi_checks++;
    if ((m.d) != (-693.57812500)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=m.d expected=%.8f actual=%.8f\n", (double)(-693.57812500), (double)(m.d));
        exit(1);
    }
    g_abi_checks++;
    if ((m.i) != ((int32_t)(-98793830))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=m.i expected=%d actual=%d\n", (int)((int32_t)(-98793830)), (int)(m.i));
        exit(1);
    }
    g_abi_checks++;
    if ((m.f) != (-47.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=m.f expected=%.6f actual=%.6f\n", (double)(-47.562500f), (double)(m.f));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (-132.45312500)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(-132.45312500), (double)(d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.a) != ((int64_t)(-8905120227295791LL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=l.a expected=%lld actual=%lld\n", (long long)((int64_t)(-8905120227295791LL)), (long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (853.93750000)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(853.93750000), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((int64_t)(-225402276967406525LL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=l.c expected=%lld actual=%lld\n", (long long)((int64_t)(-225402276967406525LL)), (long long)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((l.d) != (-94.03125000)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=l.d expected=%.8f actual=%.8f\n", (double)(-94.03125000), (double)(l.d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.e) != ((uint32_t)(2138031130U))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=l.e expected=%u actual=%u\n", (unsigned int)((uint32_t)(2138031130U)), (unsigned int)(l.e));
        exit(1);
    }
    g_abi_checks++;
    if ((l.f) != (23.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=l.f expected=%.6f actual=%.6f\n", (double)(23.625000f), (double)(l.f));
        exit(1);
    }
    g_abi_checks++;
    if ((l.g) != ((int64_t)(-171696741833350072LL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=l.g expected=%lld actual=%lld\n", (long long)((int64_t)(-171696741833350072LL)), (long long)(l.g));
        exit(1);
    }
    g_abi_checks++;
    if ((l.h) != ((uint64_t)(763134643477996086ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=l.h expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(763134643477996086ULL)), (unsigned long long)(l.h));
        exit(1);
    }
    g_abi_checks++;
    if ((f) != (-212.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb1_impl side=caller_cb param=f expected=%.6f actual=%.6f\n", (double)(-212.625000f), (double)(f));
        exit(1);
    }
    return (SCbMix){ .d = 932.57812500, .i = (int32_t)(714547713), .f = 204.312500f };
}

static SCbLarge cb2_impl(SCbLarge l, int64_t k, SCbMix m, double d) {
    g_abi_checks++;
    if ((l.a) != ((int64_t)(62315703734988818LL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=l.a expected=%lld actual=%lld\n", (long long)((int64_t)(62315703734988818LL)), (long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (-426.92187500)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(-426.92187500), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((int64_t)(120820626290054535LL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=l.c expected=%lld actual=%lld\n", (long long)((int64_t)(120820626290054535LL)), (long long)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((l.d) != (867.25000000)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=l.d expected=%.8f actual=%.8f\n", (double)(867.25000000), (double)(l.d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.e) != ((uint32_t)(1851782128U))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=l.e expected=%u actual=%u\n", (unsigned int)((uint32_t)(1851782128U)), (unsigned int)(l.e));
        exit(1);
    }
    g_abi_checks++;
    if ((l.f) != (59.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=l.f expected=%.6f actual=%.6f\n", (double)(59.187500f), (double)(l.f));
        exit(1);
    }
    g_abi_checks++;
    if ((l.g) != ((int64_t)(-213243904454231091LL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=l.g expected=%lld actual=%lld\n", (long long)((int64_t)(-213243904454231091LL)), (long long)(l.g));
        exit(1);
    }
    g_abi_checks++;
    if ((l.h) != ((uint64_t)(883019665681019369ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=l.h expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(883019665681019369ULL)), (unsigned long long)(l.h));
        exit(1);
    }
    g_abi_checks++;
    if ((k) != ((int64_t)(-228968641562565132LL))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=k expected=%lld actual=%lld\n", (long long)((int64_t)(-228968641562565132LL)), (long long)(k));
        exit(1);
    }
    g_abi_checks++;
    if ((m.d) != (720.20312500)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=m.d expected=%.8f actual=%.8f\n", (double)(720.20312500), (double)(m.d));
        exit(1);
    }
    g_abi_checks++;
    if ((m.i) != ((int32_t)(-870220547))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=m.i expected=%d actual=%d\n", (int)((int32_t)(-870220547)), (int)(m.i));
        exit(1);
    }
    g_abi_checks++;
    if ((m.f) != (-166.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=m.f expected=%.6f actual=%.6f\n", (double)(-166.687500f), (double)(m.f));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (-166.64062500)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=cb2_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(-166.64062500), (double)(d));
        exit(1);
    }
    return (SCbLarge){ .a = (int64_t)(178284142461240280LL), .b = 563.35937500, .c = (int64_t)(53534332855963617LL), .d = 901.92187500, .e = (uint32_t)(2231050241U), .f = 160.000000f, .g = (int64_t)(45804708659057537LL), .h = (uint64_t)(474027689580293827ULL) };
}

int main(void) {
    { SCbMix r = abi_callback_dispatch(cb1_impl, cb2_impl, (int32_t)(-915176473), 449.92187500);
    g_abi_checks++;
    if ((r.d) != (-481.68750000)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(-481.68750000), (double)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.i) != ((int32_t)(541346420))) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=caller param=ret.i expected=%d actual=%d\n", (int)((int32_t)(541346420)), (int)(r.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (-41.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=6003 func=abi_callback_dispatch side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(-41.375000f), (double)(r.f));
        exit(1);
    }
    }
    printf("ABI_OK seed=6003 checks=%d\n", g_abi_checks);
    return 0;
}
