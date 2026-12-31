/* Auto-generated ABI caller (seed=6001) */
#include "abi_common.h"

int g_abi_checks = 0;

static SCbMix cb1_impl(int32_t a, SCbMix m, double d, SCbLarge l, float f) {
    g_abi_checks++;
    if ((a) != ((int32_t)(118331578))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb1_impl side=caller_cb param=a expected=%d actual=%d\n", (int)((int32_t)(118331578)), (int)(a));
        exit(1);
    }
    g_abi_checks++;
    if ((m.b) != ((uint8_t)(231U))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb1_impl side=caller_cb param=m.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(231U)), (unsigned int)(m.b));
        exit(1);
    }
    g_abi_checks++;
    if ((m.f) != (93.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb1_impl side=caller_cb param=m.f expected=%.6f actual=%.6f\n", (double)(93.000000f), (double)(m.f));
        exit(1);
    }
    g_abi_checks++;
    if ((m.d) != (-833.23437500)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb1_impl side=caller_cb param=m.d expected=%.8f actual=%.8f\n", (double)(-833.23437500), (double)(m.d));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (120.10937500)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb1_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(120.10937500), (double)(d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.a) != ((uint64_t)(823858925537705946ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb1_impl side=caller_cb param=l.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(823858925537705946ULL)), (unsigned long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != ((uint64_t)(1055484929301611278ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb1_impl side=caller_cb param=l.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(1055484929301611278ULL)), (unsigned long long)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((uint8_t)(44U))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb1_impl side=caller_cb param=l.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(44U)), (unsigned int)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((f) != (-139.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb1_impl side=caller_cb param=f expected=%.6f actual=%.6f\n", (double)(-139.437500f), (double)(f));
        exit(1);
    }
    return (SCbMix){ .b = (uint8_t)(167U), .f = 216.875000f, .d = 282.78125000 };
}

static SCbLarge cb2_impl(SCbLarge l, int64_t k, SCbMix m, double d) {
    g_abi_checks++;
    if ((l.a) != ((uint64_t)(81269691966798775ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb2_impl side=caller_cb param=l.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(81269691966798775ULL)), (unsigned long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != ((uint64_t)(911050641225466680ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb2_impl side=caller_cb param=l.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(911050641225466680ULL)), (unsigned long long)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((uint8_t)(153U))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb2_impl side=caller_cb param=l.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(153U)), (unsigned int)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((k) != ((int64_t)(190567250847844579LL))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb2_impl side=caller_cb param=k expected=%lld actual=%lld\n", (long long)((int64_t)(190567250847844579LL)), (long long)(k));
        exit(1);
    }
    g_abi_checks++;
    if ((m.b) != ((uint8_t)(125U))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb2_impl side=caller_cb param=m.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(125U)), (unsigned int)(m.b));
        exit(1);
    }
    g_abi_checks++;
    if ((m.f) != (-26.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb2_impl side=caller_cb param=m.f expected=%.6f actual=%.6f\n", (double)(-26.625000f), (double)(m.f));
        exit(1);
    }
    g_abi_checks++;
    if ((m.d) != (-969.12500000)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb2_impl side=caller_cb param=m.d expected=%.8f actual=%.8f\n", (double)(-969.12500000), (double)(m.d));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (641.64062500)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=cb2_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(641.64062500), (double)(d));
        exit(1);
    }
    return (SCbLarge){ .a = (uint64_t)(890586373624069359ULL), .b = (uint64_t)(1142655251458620047ULL), .c = (uint8_t)(220U) };
}

int main(void) {
    { SCbMix r = abi_callback_dispatch(cb1_impl, cb2_impl, (int32_t)(969530434), -116.51562500);
    g_abi_checks++;
    if ((r.b) != ((uint8_t)(242U))) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=abi_callback_dispatch side=caller param=ret.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(242U)), (unsigned int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (92.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=abi_callback_dispatch side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(92.750000f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (-979.10937500)) {
        fprintf(stderr, "ABI_FAIL seed=6001 func=abi_callback_dispatch side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(-979.10937500), (double)(r.d));
        exit(1);
    }
    }
    printf("ABI_OK seed=6001 checks=%d\n", g_abi_checks);
    return 0;
}
