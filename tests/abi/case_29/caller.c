/* Auto-generated ABI caller (seed=6004) */
#include "abi_common.h"

int g_abi_checks = 0;

static SCbMix cb1_impl(int32_t a, SCbMix m, double d, SCbLarge l, float f) {
    g_abi_checks++;
    if ((a) != ((int32_t)(435711811))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=a expected=%d actual=%d\n", (int)((int32_t)(435711811)), (int)(a));
        exit(1);
    }
    g_abi_checks++;
    if ((m.a) != (17.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=m.a expected=%.6f actual=%.6f\n", (double)(17.875000f), (double)(m.a));
        exit(1);
    }
    g_abi_checks++;
    if ((m.i) != ((int32_t)(487206429))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=m.i expected=%d actual=%d\n", (int)((int32_t)(487206429)), (int)(m.i));
        exit(1);
    }
    g_abi_checks++;
    if ((m.b) != (-209.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=m.b expected=%.6f actual=%.6f\n", (double)(-209.250000f), (double)(m.b));
        exit(1);
    }
    g_abi_checks++;
    if ((m.c) != (-241.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=m.c expected=%.6f actual=%.6f\n", (double)(-241.625000f), (double)(m.c));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (656.26562500)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(656.26562500), (double)(d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.a) != ((uint64_t)(580462120965174464ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=l.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(580462120965174464ULL)), (unsigned long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (-206.62500000)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(-206.62500000), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((int64_t)(-58185028038721102LL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=l.c expected=%lld actual=%lld\n", (long long)((int64_t)(-58185028038721102LL)), (long long)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((l.d) != (471.17187500)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=l.d expected=%.8f actual=%.8f\n", (double)(471.17187500), (double)(l.d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.e) != ((uint64_t)(109240431818539487ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=l.e expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(109240431818539487ULL)), (unsigned long long)(l.e));
        exit(1);
    }
    g_abi_checks++;
    if ((l.f) != (-327.51562500)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=l.f expected=%.8f actual=%.8f\n", (double)(-327.51562500), (double)(l.f));
        exit(1);
    }
    g_abi_checks++;
    if ((l.g) != ((int32_t)(199024722))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=l.g expected=%d actual=%d\n", (int)((int32_t)(199024722)), (int)(l.g));
        exit(1);
    }
    g_abi_checks++;
    if ((l.h) != (35.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=l.h expected=%.6f actual=%.6f\n", (double)(35.062500f), (double)(l.h));
        exit(1);
    }
    g_abi_checks++;
    if ((l.k) != ((int64_t)(-30290039153294772LL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=l.k expected=%lld actual=%lld\n", (long long)((int64_t)(-30290039153294772LL)), (long long)(l.k));
        exit(1);
    }
    g_abi_checks++;
    if ((f) != (-56.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb1_impl side=caller_cb param=f expected=%.6f actual=%.6f\n", (double)(-56.750000f), (double)(f));
        exit(1);
    }
    return (SCbMix){ .a = -124.125000f, .i = (int32_t)(295179289), .b = 45.875000f, .c = -42.062500f };
}

static SCbLarge cb2_impl(SCbLarge l, int64_t k, SCbMix m, double d) {
    g_abi_checks++;
    if ((l.a) != ((uint64_t)(739771173028653513ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=l.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(739771173028653513ULL)), (unsigned long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (-822.12500000)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(-822.12500000), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((int64_t)(-55449453794018063LL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=l.c expected=%lld actual=%lld\n", (long long)((int64_t)(-55449453794018063LL)), (long long)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((l.d) != (332.34375000)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=l.d expected=%.8f actual=%.8f\n", (double)(332.34375000), (double)(l.d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.e) != ((uint64_t)(777030310132398910ULL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=l.e expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(777030310132398910ULL)), (unsigned long long)(l.e));
        exit(1);
    }
    g_abi_checks++;
    if ((l.f) != (-647.78125000)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=l.f expected=%.8f actual=%.8f\n", (double)(-647.78125000), (double)(l.f));
        exit(1);
    }
    g_abi_checks++;
    if ((l.g) != ((int32_t)(607293409))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=l.g expected=%d actual=%d\n", (int)((int32_t)(607293409)), (int)(l.g));
        exit(1);
    }
    g_abi_checks++;
    if ((l.h) != (81.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=l.h expected=%.6f actual=%.6f\n", (double)(81.437500f), (double)(l.h));
        exit(1);
    }
    g_abi_checks++;
    if ((l.k) != ((int64_t)(180810661014243390LL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=l.k expected=%lld actual=%lld\n", (long long)((int64_t)(180810661014243390LL)), (long long)(l.k));
        exit(1);
    }
    g_abi_checks++;
    if ((k) != ((int64_t)(242114049601897544LL))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=k expected=%lld actual=%lld\n", (long long)((int64_t)(242114049601897544LL)), (long long)(k));
        exit(1);
    }
    g_abi_checks++;
    if ((m.a) != (-167.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=m.a expected=%.6f actual=%.6f\n", (double)(-167.187500f), (double)(m.a));
        exit(1);
    }
    g_abi_checks++;
    if ((m.i) != ((int32_t)(788859950))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=m.i expected=%d actual=%d\n", (int)((int32_t)(788859950)), (int)(m.i));
        exit(1);
    }
    g_abi_checks++;
    if ((m.b) != (206.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=m.b expected=%.6f actual=%.6f\n", (double)(206.875000f), (double)(m.b));
        exit(1);
    }
    g_abi_checks++;
    if ((m.c) != (-72.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=m.c expected=%.6f actual=%.6f\n", (double)(-72.250000f), (double)(m.c));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (161.59375000)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=cb2_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(161.59375000), (double)(d));
        exit(1);
    }
    return (SCbLarge){ .a = (uint64_t)(139179183782399870ULL), .b = 117.03125000, .c = (int64_t)(-234811109305095491LL), .d = 59.07812500, .e = (uint64_t)(481860213303971839ULL), .f = 610.71875000, .g = (int32_t)(-465666053), .h = 12.562500f, .k = (int64_t)(-68896663337629798LL) };
}

int main(void) {
    { SCbMix r = abi_callback_dispatch(cb1_impl, cb2_impl, (int32_t)(-684737278), -474.62500000);
    g_abi_checks++;
    if ((r.a) != (220.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(220.937500f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.i) != ((int32_t)(-509135380))) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=caller param=ret.i expected=%d actual=%d\n", (int)((int32_t)(-509135380)), (int)(r.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-255.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(-255.312500f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (120.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=6004 func=abi_callback_dispatch side=caller param=ret.c expected=%.6f actual=%.6f\n", (double)(120.000000f), (double)(r.c));
        exit(1);
    }
    }
    printf("ABI_OK seed=6004 checks=%d\n", g_abi_checks);
    return 0;
}
