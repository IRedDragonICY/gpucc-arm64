/* Auto-generated ABI callee (seed=5003) */
#include "abi_common.h"

static void abi_variadic_mix_check_copy(va_list ap_copy) {
    int64_t c_0 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_0) != ((int64_t)(-114770039561745282LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_0 expected=%lld actual=%lld\n", (long long)((int64_t)(-114770039561745282LL)), (long long)(c_0));
        exit(1);
    }
    int32_t c_1 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_1) != ((int32_t)(-866430037))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_1 expected=%d actual=%d\n", (int)((int32_t)(-866430037)), (int)(c_1));
        exit(1);
    }
    double c_2 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_2) != (989.54687500)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_2 expected=%.8f actual=%.8f\n", (double)(989.54687500), (double)(c_2));
        exit(1);
    }
    double c_3 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_3) != (754.87500000)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_3 expected=%.8f actual=%.8f\n", (double)(754.87500000), (double)(c_3));
        exit(1);
    }
    int64_t c_4 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_4) != ((int64_t)(-167124551749896800LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_4 expected=%lld actual=%lld\n", (long long)((int64_t)(-167124551749896800LL)), (long long)(c_4));
        exit(1);
    }
    double c_5 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_5) != (-684.12500000)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_5 expected=%.8f actual=%.8f\n", (double)(-684.12500000), (double)(c_5));
        exit(1);
    }
    double c_6 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_6) != (-928.04687500)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_6 expected=%.8f actual=%.8f\n", (double)(-928.04687500), (double)(c_6));
        exit(1);
    }
    int64_t c_7 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_7) != ((int64_t)(-227350002596872465LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_7 expected=%lld actual=%lld\n", (long long)((int64_t)(-227350002596872465LL)), (long long)(c_7));
        exit(1);
    }
    double c_8 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_8) != (363.43750000)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_8 expected=%.8f actual=%.8f\n", (double)(363.43750000), (double)(c_8));
        exit(1);
    }
    double c_9 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_9) != (818.85937500)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_9 expected=%.8f actual=%.8f\n", (double)(818.85937500), (double)(c_9));
        exit(1);
    }
    double c_10 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_10) != (-168.98437500)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_10 expected=%.8f actual=%.8f\n", (double)(-168.98437500), (double)(c_10));
        exit(1);
    }
    int64_t c_11 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_11) != ((int64_t)(103124690121680500LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_11 expected=%lld actual=%lld\n", (long long)((int64_t)(103124690121680500LL)), (long long)(c_11));
        exit(1);
    }
    int64_t c_12 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_12) != ((int64_t)(-268776156022901715LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_12 expected=%lld actual=%lld\n", (long long)((int64_t)(-268776156022901715LL)), (long long)(c_12));
        exit(1);
    }
    int32_t c_13 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_13) != ((int32_t)(549213057))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_13 expected=%d actual=%d\n", (int)((int32_t)(549213057)), (int)(c_13));
        exit(1);
    }
    const char *c_14 = va_arg(ap_copy, const char *);
    g_abi_checks++;
    if (!c_14 || strcmp(c_14, "vstr_5003_14") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_14 expected=vstr_5003_14 actual=%s\n", c_14 ? c_14 : "NULL");
        exit(1);
    }
    double c_15 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_15) != (-1022.75000000)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_15 expected=%.8f actual=%.8f\n", (double)(-1022.75000000), (double)(c_15));
        exit(1);
    }
    int32_t c_16 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_16) != ((int32_t)(587054022))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_16 expected=%d actual=%d\n", (int)((int32_t)(587054022)), (int)(c_16));
        exit(1);
    }
    double c_17 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_17) != (-625.01562500)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_17 expected=%.8f actual=%.8f\n", (double)(-625.01562500), (double)(c_17));
        exit(1);
    }
    int32_t c_18 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_18) != ((int32_t)(500695948))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_18 expected=%d actual=%d\n", (int)((int32_t)(500695948)), (int)(c_18));
        exit(1);
    }
    const char *c_19 = va_arg(ap_copy, const char *);
    g_abi_checks++;
    if (!c_19 || strcmp(c_19, "vstr_5003_19") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix_copy side=callee param=va_19 expected=vstr_5003_19 actual=%s\n", c_19 ? c_19 : "NULL");
        exit(1);
    }
}

int64_t abi_variadic_mix(const char *fmt, int32_t f_tag, double f_d0, int64_t f_q0, double f_d1, ...) {
    (void)fmt;
    g_abi_checks++;
    if ((f_tag) != ((int32_t)(-666856582))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=f_tag expected=%d actual=%d\n", (int)((int32_t)(-666856582)), (int)(f_tag));
        exit(1);
    }
    g_abi_checks++;
    if ((f_d0) != (302.71875000)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=f_d0 expected=%.8f actual=%.8f\n", (double)(302.71875000), (double)(f_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((f_q0) != ((int64_t)(224407660980712987LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=f_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(224407660980712987LL)), (long long)(f_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((f_d1) != (587.03125000)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=f_d1 expected=%.8f actual=%.8f\n", (double)(587.03125000), (double)(f_d1));
        exit(1);
    }
    va_list ap, ap2;
    va_start(ap, f_d1);
    va_copy(ap2, ap);
    int64_t v_0 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_0) != ((int64_t)(-114770039561745282LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_0 expected=%lld actual=%lld\n", (long long)((int64_t)(-114770039561745282LL)), (long long)(v_0));
        exit(1);
    }
    int32_t v_1 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_1) != ((int32_t)(-866430037))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_1 expected=%d actual=%d\n", (int)((int32_t)(-866430037)), (int)(v_1));
        exit(1);
    }
    double v_2 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_2) != (989.54687500)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_2 expected=%.8f actual=%.8f\n", (double)(989.54687500), (double)(v_2));
        exit(1);
    }
    double v_3 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_3) != (754.87500000)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_3 expected=%.8f actual=%.8f\n", (double)(754.87500000), (double)(v_3));
        exit(1);
    }
    int64_t v_4 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_4) != ((int64_t)(-167124551749896800LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_4 expected=%lld actual=%lld\n", (long long)((int64_t)(-167124551749896800LL)), (long long)(v_4));
        exit(1);
    }
    double v_5 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_5) != (-684.12500000)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_5 expected=%.8f actual=%.8f\n", (double)(-684.12500000), (double)(v_5));
        exit(1);
    }
    double v_6 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_6) != (-928.04687500)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_6 expected=%.8f actual=%.8f\n", (double)(-928.04687500), (double)(v_6));
        exit(1);
    }
    int64_t v_7 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_7) != ((int64_t)(-227350002596872465LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_7 expected=%lld actual=%lld\n", (long long)((int64_t)(-227350002596872465LL)), (long long)(v_7));
        exit(1);
    }
    double v_8 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_8) != (363.43750000)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_8 expected=%.8f actual=%.8f\n", (double)(363.43750000), (double)(v_8));
        exit(1);
    }
    double v_9 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_9) != (818.85937500)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_9 expected=%.8f actual=%.8f\n", (double)(818.85937500), (double)(v_9));
        exit(1);
    }
    double v_10 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_10) != (-168.98437500)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_10 expected=%.8f actual=%.8f\n", (double)(-168.98437500), (double)(v_10));
        exit(1);
    }
    int64_t v_11 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_11) != ((int64_t)(103124690121680500LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_11 expected=%lld actual=%lld\n", (long long)((int64_t)(103124690121680500LL)), (long long)(v_11));
        exit(1);
    }
    int64_t v_12 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_12) != ((int64_t)(-268776156022901715LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_12 expected=%lld actual=%lld\n", (long long)((int64_t)(-268776156022901715LL)), (long long)(v_12));
        exit(1);
    }
    int32_t v_13 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_13) != ((int32_t)(549213057))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_13 expected=%d actual=%d\n", (int)((int32_t)(549213057)), (int)(v_13));
        exit(1);
    }
    const char *v_14 = va_arg(ap, const char *);
    g_abi_checks++;
    if (!v_14 || strcmp(v_14, "vstr_5003_14") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_14 expected=vstr_5003_14 actual=%s\n", v_14 ? v_14 : "NULL");
        exit(1);
    }
    double v_15 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_15) != (-1022.75000000)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_15 expected=%.8f actual=%.8f\n", (double)(-1022.75000000), (double)(v_15));
        exit(1);
    }
    int32_t v_16 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_16) != ((int32_t)(587054022))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_16 expected=%d actual=%d\n", (int)((int32_t)(587054022)), (int)(v_16));
        exit(1);
    }
    double v_17 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_17) != (-625.01562500)) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_17 expected=%.8f actual=%.8f\n", (double)(-625.01562500), (double)(v_17));
        exit(1);
    }
    int32_t v_18 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_18) != ((int32_t)(500695948))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_18 expected=%d actual=%d\n", (int)((int32_t)(500695948)), (int)(v_18));
        exit(1);
    }
    const char *v_19 = va_arg(ap, const char *);
    g_abi_checks++;
    if (!v_19 || strcmp(v_19, "vstr_5003_19") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=callee param=va_19 expected=vstr_5003_19 actual=%s\n", v_19 ? v_19 : "NULL");
        exit(1);
    }
    abi_variadic_mix_check_copy(ap2);
    va_end(ap2);
    va_end(ap);
    return (int64_t)(225537129025380358LL);
}

