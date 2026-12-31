/* Auto-generated ABI callee (seed=1002) */
#include "abi_common.h"

SInt abi_small_0(int32_t p_i0, SInt p_s0, double p_d0, SSse p_s1, float p_f0, SMixA p_s2, int64_t p_q0, SMixB p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(583985680))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(583985680)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.a) != ((int32_t)(-123772767))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s0.a expected=%d actual=%d\n", (int)((int32_t)(-123772767)), (int)(p_s0.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.b) != ((int32_t)(685860802))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s0.b expected=%d actual=%d\n", (int)((int32_t)(685860802)), (int)(p_s0.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.c) != ((int16_t)(4681))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s0.c expected=%d actual=%d\n", (int)((int16_t)(4681)), (int)(p_s0.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.d) != ((int8_t)(-68))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s0.d expected=%d actual=%d\n", (int)((int8_t)(-68)), (int)(p_s0.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (534.68750000)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(534.68750000), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.a) != (-408.87500000)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s1.a expected=%.8f actual=%.8f\n", (double)(-408.87500000), (double)(p_s1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (19.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(19.375000f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.a) != (-148.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s2.a expected=%.6f actual=%.6f\n", (double)(-148.187500f), (double)(p_s2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.i) != ((int32_t)(462137042))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s2.i expected=%d actual=%d\n", (int)((int32_t)(462137042)), (int)(p_s2.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.b) != (-162.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s2.b expected=%.6f actual=%.6f\n", (double)(-162.375000f), (double)(p_s2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.c) != (-49.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s2.c expected=%.6f actual=%.6f\n", (double)(-49.500000f), (double)(p_s2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(-213151885850228051LL))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(-213151885850228051LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.a) != (28.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s3.a expected=%.6f actual=%.6f\n", (double)(28.937500f), (double)(p_s3.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.b) != (202.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s3.b expected=%.6f actual=%.6f\n", (double)(202.687500f), (double)(p_s3.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.q) != ((int64_t)(121189446286418551LL))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_0 side=callee param=p_s3.q expected=%lld actual=%lld\n", (long long)((int64_t)(121189446286418551LL)), (long long)(p_s3.q));
        exit(1);
    }
    return (SInt){ .a = (int32_t)(-426135740), .b = (int32_t)(-756602589), .c = (int16_t)(11206), .d = (int8_t)(100) };
}

SSse abi_small_1(int32_t p_i0, SSse p_s0, double p_d0, SMixA p_s1, float p_f0, SMixB p_s2, int64_t p_q0, SInt p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(973069233))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(973069233)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.a) != (180.98437500)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s0.a expected=%.8f actual=%.8f\n", (double)(180.98437500), (double)(p_s0.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (763.14062500)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(763.14062500), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.a) != (221.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s1.a expected=%.6f actual=%.6f\n", (double)(221.250000f), (double)(p_s1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.i) != ((int32_t)(701256071))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s1.i expected=%d actual=%d\n", (int)((int32_t)(701256071)), (int)(p_s1.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.b) != (-125.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s1.b expected=%.6f actual=%.6f\n", (double)(-125.062500f), (double)(p_s1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.c) != (86.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s1.c expected=%.6f actual=%.6f\n", (double)(86.437500f), (double)(p_s1.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (-112.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(-112.312500f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.a) != (-215.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s2.a expected=%.6f actual=%.6f\n", (double)(-215.562500f), (double)(p_s2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.b) != (-141.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s2.b expected=%.6f actual=%.6f\n", (double)(-141.625000f), (double)(p_s2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.q) != ((int64_t)(-151901064441965928LL))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s2.q expected=%lld actual=%lld\n", (long long)((int64_t)(-151901064441965928LL)), (long long)(p_s2.q));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(157014497119202382LL))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(157014497119202382LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.a) != ((int32_t)(91539334))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s3.a expected=%d actual=%d\n", (int)((int32_t)(91539334)), (int)(p_s3.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.b) != ((int32_t)(867029685))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s3.b expected=%d actual=%d\n", (int)((int32_t)(867029685)), (int)(p_s3.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.c) != ((int16_t)(-14275))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s3.c expected=%d actual=%d\n", (int)((int16_t)(-14275)), (int)(p_s3.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.d) != ((int8_t)(109))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_1 side=callee param=p_s3.d expected=%d actual=%d\n", (int)((int8_t)(109)), (int)(p_s3.d));
        exit(1);
    }
    return (SSse){ .a = 400.15625000 };
}

SMixA abi_small_2(int32_t p_i0, SMixA p_s0, double p_d0, SMixB p_s1, float p_f0, SInt p_s2, int64_t p_q0, SSse p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(737447392))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(737447392)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.a) != (181.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s0.a expected=%.6f actual=%.6f\n", (double)(181.437500f), (double)(p_s0.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.i) != ((int32_t)(873624979))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s0.i expected=%d actual=%d\n", (int)((int32_t)(873624979)), (int)(p_s0.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.b) != (-138.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s0.b expected=%.6f actual=%.6f\n", (double)(-138.562500f), (double)(p_s0.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.c) != (181.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s0.c expected=%.6f actual=%.6f\n", (double)(181.000000f), (double)(p_s0.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (358.53125000)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(358.53125000), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.a) != (214.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s1.a expected=%.6f actual=%.6f\n", (double)(214.625000f), (double)(p_s1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.b) != (142.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s1.b expected=%.6f actual=%.6f\n", (double)(142.937500f), (double)(p_s1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.q) != ((int64_t)(143792884538861370LL))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s1.q expected=%lld actual=%lld\n", (long long)((int64_t)(143792884538861370LL)), (long long)(p_s1.q));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (43.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(43.937500f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.a) != ((int32_t)(-372937015))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s2.a expected=%d actual=%d\n", (int)((int32_t)(-372937015)), (int)(p_s2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.b) != ((int32_t)(-840356422))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s2.b expected=%d actual=%d\n", (int)((int32_t)(-840356422)), (int)(p_s2.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.c) != ((int16_t)(4546))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s2.c expected=%d actual=%d\n", (int)((int16_t)(4546)), (int)(p_s2.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.d) != ((int8_t)(101))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s2.d expected=%d actual=%d\n", (int)((int8_t)(101)), (int)(p_s2.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(175304558706969799LL))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(175304558706969799LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.a) != (111.89062500)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_2 side=callee param=p_s3.a expected=%.8f actual=%.8f\n", (double)(111.89062500), (double)(p_s3.a));
        exit(1);
    }
    return (SMixA){ .a = 148.500000f, .i = (int32_t)(434591127), .b = 230.625000f, .c = -132.125000f };
}

SMixB abi_small_3(int32_t p_i0, SMixB p_s0, double p_d0, SInt p_s1, float p_f0, SSse p_s2, int64_t p_q0, SMixA p_s3) {
    g_abi_checks++;
    if ((p_i0) != ((int32_t)(412311357))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_i0 expected=%d actual=%d\n", (int)((int32_t)(412311357)), (int)(p_i0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.a) != (-29.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s0.a expected=%.6f actual=%.6f\n", (double)(-29.562500f), (double)(p_s0.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.b) != (-136.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s0.b expected=%.6f actual=%.6f\n", (double)(-136.312500f), (double)(p_s0.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s0.q) != ((int64_t)(-121005605095958400LL))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s0.q expected=%lld actual=%lld\n", (long long)((int64_t)(-121005605095958400LL)), (long long)(p_s0.q));
        exit(1);
    }
    g_abi_checks++;
    if ((p_d0) != (-610.75000000)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_d0 expected=%.8f actual=%.8f\n", (double)(-610.75000000), (double)(p_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.a) != ((int32_t)(-979267848))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s1.a expected=%d actual=%d\n", (int)((int32_t)(-979267848)), (int)(p_s1.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.b) != ((int32_t)(-189566823))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s1.b expected=%d actual=%d\n", (int)((int32_t)(-189566823)), (int)(p_s1.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.c) != ((int16_t)(28562))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s1.c expected=%d actual=%d\n", (int)((int16_t)(28562)), (int)(p_s1.c));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s1.d) != ((int8_t)(-22))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s1.d expected=%d actual=%d\n", (int)((int8_t)(-22)), (int)(p_s1.d));
        exit(1);
    }
    g_abi_checks++;
    if ((p_f0) != (-149.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_f0 expected=%.6f actual=%.6f\n", (double)(-149.500000f), (double)(p_f0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s2.a) != (-790.54687500)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s2.a expected=%.8f actual=%.8f\n", (double)(-790.54687500), (double)(p_s2.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_q0) != ((int64_t)(-98539079753759562LL))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(-98539079753759562LL)), (long long)(p_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.a) != (243.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s3.a expected=%.6f actual=%.6f\n", (double)(243.750000f), (double)(p_s3.a));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.i) != ((int32_t)(355468484))) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s3.i expected=%d actual=%d\n", (int)((int32_t)(355468484)), (int)(p_s3.i));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.b) != (156.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s3.b expected=%.6f actual=%.6f\n", (double)(156.250000f), (double)(p_s3.b));
        exit(1);
    }
    g_abi_checks++;
    if ((p_s3.c) != (111.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=1002 func=abi_small_3 side=callee param=p_s3.c expected=%.6f actual=%.6f\n", (double)(111.875000f), (double)(p_s3.c));
        exit(1);
    }
    return (SMixB){ .a = -158.250000f, .b = -181.687500f, .q = (int64_t)(-254278504485626569LL) };
}

