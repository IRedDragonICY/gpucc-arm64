/* Auto-generated ABI caller (seed=6002) */
#include "abi_common.h"

int g_abi_checks = 0;

static SCbMix cb1_impl(int32_t a, SCbMix m, double d, SCbLarge l, float f) {
    g_abi_checks++;
    if ((a) != ((int32_t)(84513327))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=a expected=%d actual=%d\n", (int)((int32_t)(84513327)), (int)(a));
        exit(1);
    }
    g_abi_checks++;
    if ((m.b) != ((uint8_t)(23U))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=m.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(23U)), (unsigned int)(m.b));
        exit(1);
    }
    g_abi_checks++;
    if ((m.f) != (-24.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=m.f expected=%.6f actual=%.6f\n", (double)(-24.125000f), (double)(m.f));
        exit(1);
    }
    g_abi_checks++;
    if ((m.d) != (-611.32812500)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=m.d expected=%.8f actual=%.8f\n", (double)(-611.32812500), (double)(m.d));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (-245.98437500)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(-245.98437500), (double)(d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.a) != ((uint64_t)(994060149023002997ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=l.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(994060149023002997ULL)), (unsigned long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (58.71875000)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(58.71875000), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((int64_t)(-285669815889852759LL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=l.c expected=%lld actual=%lld\n", (long long)((int64_t)(-285669815889852759LL)), (long long)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((l.d) != (-276.14062500)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=l.d expected=%.8f actual=%.8f\n", (double)(-276.14062500), (double)(l.d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.e) != ((uint64_t)(733198740927487676ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=l.e expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(733198740927487676ULL)), (unsigned long long)(l.e));
        exit(1);
    }
    g_abi_checks++;
    if ((l.f) != (253.14062500)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=l.f expected=%.8f actual=%.8f\n", (double)(253.14062500), (double)(l.f));
        exit(1);
    }
    g_abi_checks++;
    if ((l.g) != ((int32_t)(-672452673))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=l.g expected=%d actual=%d\n", (int)((int32_t)(-672452673)), (int)(l.g));
        exit(1);
    }
    g_abi_checks++;
    if ((l.h) != (-57.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=l.h expected=%.6f actual=%.6f\n", (double)(-57.562500f), (double)(l.h));
        exit(1);
    }
    g_abi_checks++;
    if ((l.k) != ((int64_t)(-128323306952405608LL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=l.k expected=%lld actual=%lld\n", (long long)((int64_t)(-128323306952405608LL)), (long long)(l.k));
        exit(1);
    }
    g_abi_checks++;
    if ((f) != (-41.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb1_impl side=caller_cb param=f expected=%.6f actual=%.6f\n", (double)(-41.312500f), (double)(f));
        exit(1);
    }
    return (SCbMix){ .b = (uint8_t)(142U), .f = 84.250000f, .d = 91.23437500 };
}

static SCbLarge cb2_impl(SCbLarge l, int64_t k, SCbMix m, double d) {
    g_abi_checks++;
    if ((l.a) != ((uint64_t)(1066296030532309080ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=l.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(1066296030532309080ULL)), (unsigned long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (835.90625000)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(835.90625000), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((int64_t)(-284043623816081974LL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=l.c expected=%lld actual=%lld\n", (long long)((int64_t)(-284043623816081974LL)), (long long)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((l.d) != (582.46875000)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=l.d expected=%.8f actual=%.8f\n", (double)(582.46875000), (double)(l.d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.e) != ((uint64_t)(666324991825650567ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=l.e expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(666324991825650567ULL)), (unsigned long long)(l.e));
        exit(1);
    }
    g_abi_checks++;
    if ((l.f) != (-896.96875000)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=l.f expected=%.8f actual=%.8f\n", (double)(-896.96875000), (double)(l.f));
        exit(1);
    }
    g_abi_checks++;
    if ((l.g) != ((int32_t)(-292804772))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=l.g expected=%d actual=%d\n", (int)((int32_t)(-292804772)), (int)(l.g));
        exit(1);
    }
    g_abi_checks++;
    if ((l.h) != (-99.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=l.h expected=%.6f actual=%.6f\n", (double)(-99.937500f), (double)(l.h));
        exit(1);
    }
    g_abi_checks++;
    if ((l.k) != ((int64_t)(8387466473216377LL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=l.k expected=%lld actual=%lld\n", (long long)((int64_t)(8387466473216377LL)), (long long)(l.k));
        exit(1);
    }
    g_abi_checks++;
    if ((k) != ((int64_t)(-34305353460907543LL))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=k expected=%lld actual=%lld\n", (long long)((int64_t)(-34305353460907543LL)), (long long)(k));
        exit(1);
    }
    g_abi_checks++;
    if ((m.b) != ((uint8_t)(51U))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=m.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(51U)), (unsigned int)(m.b));
        exit(1);
    }
    g_abi_checks++;
    if ((m.f) != (167.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=m.f expected=%.6f actual=%.6f\n", (double)(167.312500f), (double)(m.f));
        exit(1);
    }
    g_abi_checks++;
    if ((m.d) != (-737.17187500)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=m.d expected=%.8f actual=%.8f\n", (double)(-737.17187500), (double)(m.d));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (526.87500000)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=cb2_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(526.87500000), (double)(d));
        exit(1);
    }
    return (SCbLarge){ .a = (uint64_t)(349854350838062772ULL), .b = 458.98437500, .c = (int64_t)(80557808770324481LL), .d = 618.28125000, .e = (uint64_t)(871336996184301459ULL), .f = 888.20312500, .g = (int32_t)(390364991), .h = 40.937500f, .k = (int64_t)(-100024683617979354LL) };
}

int main(void) {
    { SCbMix r = abi_callback_dispatch(cb1_impl, cb2_impl, (int32_t)(966639435), 1014.06250000);
    g_abi_checks++;
    if ((r.b) != ((uint8_t)(91U))) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=caller param=ret.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(91U)), (unsigned int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (-72.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(-72.562500f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (-527.46875000)) {
        fprintf(stderr, "ABI_FAIL seed=6002 func=abi_callback_dispatch side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(-527.46875000), (double)(r.d));
        exit(1);
    }
    }
    printf("ABI_OK seed=6002 checks=%d\n", g_abi_checks);
    return 0;
}
