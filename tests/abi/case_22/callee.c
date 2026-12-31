/* Auto-generated ABI callee (seed=5001) */
#include "abi_common.h"

static void abi_variadic_mix_check_copy(va_list ap_copy) {
    double c_0 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_0) != (970.34375000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_0 expected=%.8f actual=%.8f\n", (double)(970.34375000), (double)(c_0));
        exit(1);
    }
    double c_1 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_1) != (29.79687500)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_1 expected=%.8f actual=%.8f\n", (double)(29.79687500), (double)(c_1));
        exit(1);
    }
    double c_2 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_2) != (1003.23437500)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_2 expected=%.8f actual=%.8f\n", (double)(1003.23437500), (double)(c_2));
        exit(1);
    }
    int64_t c_3 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_3) != ((int64_t)(-249722356142680136LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_3 expected=%lld actual=%lld\n", (long long)((int64_t)(-249722356142680136LL)), (long long)(c_3));
        exit(1);
    }
    double c_4 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_4) != (-766.31250000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_4 expected=%.8f actual=%.8f\n", (double)(-766.31250000), (double)(c_4));
        exit(1);
    }
    double c_5 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_5) != (-531.51562500)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_5 expected=%.8f actual=%.8f\n", (double)(-531.51562500), (double)(c_5));
        exit(1);
    }
    double c_6 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_6) != (33.68750000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_6 expected=%.8f actual=%.8f\n", (double)(33.68750000), (double)(c_6));
        exit(1);
    }
    double c_7 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_7) != (-897.28125000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_7 expected=%.8f actual=%.8f\n", (double)(-897.28125000), (double)(c_7));
        exit(1);
    }
    int64_t c_8 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_8) != ((int64_t)(188920145944056868LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_8 expected=%lld actual=%lld\n", (long long)((int64_t)(188920145944056868LL)), (long long)(c_8));
        exit(1);
    }
    int64_t c_9 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_9) != ((int64_t)(150982591315325708LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_9 expected=%lld actual=%lld\n", (long long)((int64_t)(150982591315325708LL)), (long long)(c_9));
        exit(1);
    }
    int32_t c_10 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_10) != ((int32_t)(985014905))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_10 expected=%d actual=%d\n", (int)((int32_t)(985014905)), (int)(c_10));
        exit(1);
    }
    int32_t c_11 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_11) != ((int32_t)(-153487805))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_11 expected=%d actual=%d\n", (int)((int32_t)(-153487805)), (int)(c_11));
        exit(1);
    }
    double c_12 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_12) != (-921.15625000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_12 expected=%.8f actual=%.8f\n", (double)(-921.15625000), (double)(c_12));
        exit(1);
    }
    double c_13 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_13) != (138.60937500)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_13 expected=%.8f actual=%.8f\n", (double)(138.60937500), (double)(c_13));
        exit(1);
    }
    const char *c_14 = va_arg(ap_copy, const char *);
    g_abi_checks++;
    if (!c_14 || strcmp(c_14, "vstr_5001_14") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_14 expected=vstr_5001_14 actual=%s\n", c_14 ? c_14 : "NULL");
        exit(1);
    }
    int64_t c_15 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_15) != ((int64_t)(82819279102726160LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_15 expected=%lld actual=%lld\n", (long long)((int64_t)(82819279102726160LL)), (long long)(c_15));
        exit(1);
    }
    int32_t c_16 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_16) != ((int32_t)(-955866370))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_16 expected=%d actual=%d\n", (int)((int32_t)(-955866370)), (int)(c_16));
        exit(1);
    }
    const char *c_17 = va_arg(ap_copy, const char *);
    g_abi_checks++;
    if (!c_17 || strcmp(c_17, "vstr_5001_17") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_17 expected=vstr_5001_17 actual=%s\n", c_17 ? c_17 : "NULL");
        exit(1);
    }
    int64_t c_18 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_18) != ((int64_t)(-121222038237962463LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_18 expected=%lld actual=%lld\n", (long long)((int64_t)(-121222038237962463LL)), (long long)(c_18));
        exit(1);
    }
    int32_t c_19 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_19) != ((int32_t)(-539912160))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix_copy side=callee param=va_19 expected=%d actual=%d\n", (int)((int32_t)(-539912160)), (int)(c_19));
        exit(1);
    }
}

int64_t abi_variadic_mix(const char *fmt, int32_t f_tag, double f_d0, int64_t f_q0, double f_d1, ...) {
    (void)fmt;
    g_abi_checks++;
    if ((f_tag) != ((int32_t)(-738289327))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=f_tag expected=%d actual=%d\n", (int)((int32_t)(-738289327)), (int)(f_tag));
        exit(1);
    }
    g_abi_checks++;
    if ((f_d0) != (-488.21875000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=f_d0 expected=%.8f actual=%.8f\n", (double)(-488.21875000), (double)(f_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((f_q0) != ((int64_t)(95988160441961584LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=f_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(95988160441961584LL)), (long long)(f_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((f_d1) != (203.50000000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=f_d1 expected=%.8f actual=%.8f\n", (double)(203.50000000), (double)(f_d1));
        exit(1);
    }
    va_list ap, ap2;
    va_start(ap, f_d1);
    va_copy(ap2, ap);
    double v_0 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_0) != (970.34375000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_0 expected=%.8f actual=%.8f\n", (double)(970.34375000), (double)(v_0));
        exit(1);
    }
    double v_1 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_1) != (29.79687500)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_1 expected=%.8f actual=%.8f\n", (double)(29.79687500), (double)(v_1));
        exit(1);
    }
    double v_2 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_2) != (1003.23437500)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_2 expected=%.8f actual=%.8f\n", (double)(1003.23437500), (double)(v_2));
        exit(1);
    }
    int64_t v_3 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_3) != ((int64_t)(-249722356142680136LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_3 expected=%lld actual=%lld\n", (long long)((int64_t)(-249722356142680136LL)), (long long)(v_3));
        exit(1);
    }
    double v_4 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_4) != (-766.31250000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_4 expected=%.8f actual=%.8f\n", (double)(-766.31250000), (double)(v_4));
        exit(1);
    }
    double v_5 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_5) != (-531.51562500)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_5 expected=%.8f actual=%.8f\n", (double)(-531.51562500), (double)(v_5));
        exit(1);
    }
    double v_6 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_6) != (33.68750000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_6 expected=%.8f actual=%.8f\n", (double)(33.68750000), (double)(v_6));
        exit(1);
    }
    double v_7 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_7) != (-897.28125000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_7 expected=%.8f actual=%.8f\n", (double)(-897.28125000), (double)(v_7));
        exit(1);
    }
    int64_t v_8 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_8) != ((int64_t)(188920145944056868LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_8 expected=%lld actual=%lld\n", (long long)((int64_t)(188920145944056868LL)), (long long)(v_8));
        exit(1);
    }
    int64_t v_9 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_9) != ((int64_t)(150982591315325708LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_9 expected=%lld actual=%lld\n", (long long)((int64_t)(150982591315325708LL)), (long long)(v_9));
        exit(1);
    }
    int32_t v_10 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_10) != ((int32_t)(985014905))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_10 expected=%d actual=%d\n", (int)((int32_t)(985014905)), (int)(v_10));
        exit(1);
    }
    int32_t v_11 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_11) != ((int32_t)(-153487805))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_11 expected=%d actual=%d\n", (int)((int32_t)(-153487805)), (int)(v_11));
        exit(1);
    }
    double v_12 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_12) != (-921.15625000)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_12 expected=%.8f actual=%.8f\n", (double)(-921.15625000), (double)(v_12));
        exit(1);
    }
    double v_13 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_13) != (138.60937500)) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_13 expected=%.8f actual=%.8f\n", (double)(138.60937500), (double)(v_13));
        exit(1);
    }
    const char *v_14 = va_arg(ap, const char *);
    g_abi_checks++;
    if (!v_14 || strcmp(v_14, "vstr_5001_14") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_14 expected=vstr_5001_14 actual=%s\n", v_14 ? v_14 : "NULL");
        exit(1);
    }
    int64_t v_15 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_15) != ((int64_t)(82819279102726160LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_15 expected=%lld actual=%lld\n", (long long)((int64_t)(82819279102726160LL)), (long long)(v_15));
        exit(1);
    }
    int32_t v_16 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_16) != ((int32_t)(-955866370))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_16 expected=%d actual=%d\n", (int)((int32_t)(-955866370)), (int)(v_16));
        exit(1);
    }
    const char *v_17 = va_arg(ap, const char *);
    g_abi_checks++;
    if (!v_17 || strcmp(v_17, "vstr_5001_17") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_17 expected=vstr_5001_17 actual=%s\n", v_17 ? v_17 : "NULL");
        exit(1);
    }
    int64_t v_18 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_18) != ((int64_t)(-121222038237962463LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_18 expected=%lld actual=%lld\n", (long long)((int64_t)(-121222038237962463LL)), (long long)(v_18));
        exit(1);
    }
    int32_t v_19 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_19) != ((int32_t)(-539912160))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=callee param=va_19 expected=%d actual=%d\n", (int)((int32_t)(-539912160)), (int)(v_19));
        exit(1);
    }
    abi_variadic_mix_check_copy(ap2);
    va_end(ap2);
    va_end(ap);
    return (int64_t)(-147502992120200916LL);
}

