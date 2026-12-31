/* Auto-generated ABI callee (seed=5002) */
#include "abi_common.h"

static void abi_variadic_mix_check_copy(va_list ap_copy) {
    const char *c_0 = va_arg(ap_copy, const char *);
    g_abi_checks++;
    if (!c_0 || strcmp(c_0, "vstr_5002_0") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_0 expected=vstr_5002_0 actual=%s\n", c_0 ? c_0 : "NULL");
        exit(1);
    }
    int32_t c_1 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_1) != ((int32_t)(249809785))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_1 expected=%d actual=%d\n", (int)((int32_t)(249809785)), (int)(c_1));
        exit(1);
    }
    int32_t c_2 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_2) != ((int32_t)(-333995437))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_2 expected=%d actual=%d\n", (int)((int32_t)(-333995437)), (int)(c_2));
        exit(1);
    }
    int64_t c_3 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_3) != ((int64_t)(148918682345352239LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_3 expected=%lld actual=%lld\n", (long long)((int64_t)(148918682345352239LL)), (long long)(c_3));
        exit(1);
    }
    double c_4 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_4) != (451.48437500)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_4 expected=%.8f actual=%.8f\n", (double)(451.48437500), (double)(c_4));
        exit(1);
    }
    int64_t c_5 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_5) != ((int64_t)(-48099253035722676LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_5 expected=%lld actual=%lld\n", (long long)((int64_t)(-48099253035722676LL)), (long long)(c_5));
        exit(1);
    }
    double c_6 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_6) != (348.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_6 expected=%.8f actual=%.8f\n", (double)(348.18750000), (double)(c_6));
        exit(1);
    }
    double c_7 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_7) != (38.62500000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_7 expected=%.8f actual=%.8f\n", (double)(38.62500000), (double)(c_7));
        exit(1);
    }
    double c_8 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_8) != (171.53125000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_8 expected=%.8f actual=%.8f\n", (double)(171.53125000), (double)(c_8));
        exit(1);
    }
    double c_9 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_9) != (-377.40625000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_9 expected=%.8f actual=%.8f\n", (double)(-377.40625000), (double)(c_9));
        exit(1);
    }
    const char *c_10 = va_arg(ap_copy, const char *);
    g_abi_checks++;
    if (!c_10 || strcmp(c_10, "vstr_5002_10") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_10 expected=vstr_5002_10 actual=%s\n", c_10 ? c_10 : "NULL");
        exit(1);
    }
    int32_t c_11 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_11) != ((int32_t)(-12565912))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_11 expected=%d actual=%d\n", (int)((int32_t)(-12565912)), (int)(c_11));
        exit(1);
    }
    double c_12 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_12) != (-461.56250000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_12 expected=%.8f actual=%.8f\n", (double)(-461.56250000), (double)(c_12));
        exit(1);
    }
    double c_13 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_13) != (878.17187500)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_13 expected=%.8f actual=%.8f\n", (double)(878.17187500), (double)(c_13));
        exit(1);
    }
    int64_t c_14 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_14) != ((int64_t)(230910396475576964LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_14 expected=%lld actual=%lld\n", (long long)((int64_t)(230910396475576964LL)), (long long)(c_14));
        exit(1);
    }
    int64_t c_15 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_15) != ((int64_t)(20159625093182785LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_15 expected=%lld actual=%lld\n", (long long)((int64_t)(20159625093182785LL)), (long long)(c_15));
        exit(1);
    }
    double c_16 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_16) != (-7.85937500)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_16 expected=%.8f actual=%.8f\n", (double)(-7.85937500), (double)(c_16));
        exit(1);
    }
    int64_t c_17 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_17) != ((int64_t)(-156554911977087617LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_17 expected=%lld actual=%lld\n", (long long)((int64_t)(-156554911977087617LL)), (long long)(c_17));
        exit(1);
    }
    int32_t c_18 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_18) != ((int32_t)(-949405029))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_18 expected=%d actual=%d\n", (int)((int32_t)(-949405029)), (int)(c_18));
        exit(1);
    }
    double c_19 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_19) != (525.81250000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix_copy side=callee param=va_19 expected=%.8f actual=%.8f\n", (double)(525.81250000), (double)(c_19));
        exit(1);
    }
}

int64_t abi_variadic_mix(const char *fmt, int32_t f_tag, double f_d0, int64_t f_q0, double f_d1, ...) {
    (void)fmt;
    g_abi_checks++;
    if ((f_tag) != ((int32_t)(800471133))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=f_tag expected=%d actual=%d\n", (int)((int32_t)(800471133)), (int)(f_tag));
        exit(1);
    }
    g_abi_checks++;
    if ((f_d0) != (423.12500000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=f_d0 expected=%.8f actual=%.8f\n", (double)(423.12500000), (double)(f_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((f_q0) != ((int64_t)(59146160053232269LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=f_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(59146160053232269LL)), (long long)(f_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((f_d1) != (508.60937500)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=f_d1 expected=%.8f actual=%.8f\n", (double)(508.60937500), (double)(f_d1));
        exit(1);
    }
    va_list ap, ap2;
    va_start(ap, f_d1);
    va_copy(ap2, ap);
    const char *v_0 = va_arg(ap, const char *);
    g_abi_checks++;
    if (!v_0 || strcmp(v_0, "vstr_5002_0") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_0 expected=vstr_5002_0 actual=%s\n", v_0 ? v_0 : "NULL");
        exit(1);
    }
    int32_t v_1 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_1) != ((int32_t)(249809785))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_1 expected=%d actual=%d\n", (int)((int32_t)(249809785)), (int)(v_1));
        exit(1);
    }
    int32_t v_2 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_2) != ((int32_t)(-333995437))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_2 expected=%d actual=%d\n", (int)((int32_t)(-333995437)), (int)(v_2));
        exit(1);
    }
    int64_t v_3 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_3) != ((int64_t)(148918682345352239LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_3 expected=%lld actual=%lld\n", (long long)((int64_t)(148918682345352239LL)), (long long)(v_3));
        exit(1);
    }
    double v_4 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_4) != (451.48437500)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_4 expected=%.8f actual=%.8f\n", (double)(451.48437500), (double)(v_4));
        exit(1);
    }
    int64_t v_5 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_5) != ((int64_t)(-48099253035722676LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_5 expected=%lld actual=%lld\n", (long long)((int64_t)(-48099253035722676LL)), (long long)(v_5));
        exit(1);
    }
    double v_6 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_6) != (348.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_6 expected=%.8f actual=%.8f\n", (double)(348.18750000), (double)(v_6));
        exit(1);
    }
    double v_7 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_7) != (38.62500000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_7 expected=%.8f actual=%.8f\n", (double)(38.62500000), (double)(v_7));
        exit(1);
    }
    double v_8 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_8) != (171.53125000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_8 expected=%.8f actual=%.8f\n", (double)(171.53125000), (double)(v_8));
        exit(1);
    }
    double v_9 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_9) != (-377.40625000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_9 expected=%.8f actual=%.8f\n", (double)(-377.40625000), (double)(v_9));
        exit(1);
    }
    const char *v_10 = va_arg(ap, const char *);
    g_abi_checks++;
    if (!v_10 || strcmp(v_10, "vstr_5002_10") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_10 expected=vstr_5002_10 actual=%s\n", v_10 ? v_10 : "NULL");
        exit(1);
    }
    int32_t v_11 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_11) != ((int32_t)(-12565912))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_11 expected=%d actual=%d\n", (int)((int32_t)(-12565912)), (int)(v_11));
        exit(1);
    }
    double v_12 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_12) != (-461.56250000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_12 expected=%.8f actual=%.8f\n", (double)(-461.56250000), (double)(v_12));
        exit(1);
    }
    double v_13 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_13) != (878.17187500)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_13 expected=%.8f actual=%.8f\n", (double)(878.17187500), (double)(v_13));
        exit(1);
    }
    int64_t v_14 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_14) != ((int64_t)(230910396475576964LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_14 expected=%lld actual=%lld\n", (long long)((int64_t)(230910396475576964LL)), (long long)(v_14));
        exit(1);
    }
    int64_t v_15 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_15) != ((int64_t)(20159625093182785LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_15 expected=%lld actual=%lld\n", (long long)((int64_t)(20159625093182785LL)), (long long)(v_15));
        exit(1);
    }
    double v_16 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_16) != (-7.85937500)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_16 expected=%.8f actual=%.8f\n", (double)(-7.85937500), (double)(v_16));
        exit(1);
    }
    int64_t v_17 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_17) != ((int64_t)(-156554911977087617LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_17 expected=%lld actual=%lld\n", (long long)((int64_t)(-156554911977087617LL)), (long long)(v_17));
        exit(1);
    }
    int32_t v_18 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_18) != ((int32_t)(-949405029))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_18 expected=%d actual=%d\n", (int)((int32_t)(-949405029)), (int)(v_18));
        exit(1);
    }
    double v_19 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_19) != (525.81250000)) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=callee param=va_19 expected=%.8f actual=%.8f\n", (double)(525.81250000), (double)(v_19));
        exit(1);
    }
    abi_variadic_mix_check_copy(ap2);
    va_end(ap2);
    va_end(ap);
    return (int64_t)(16187573875726163LL);
}

