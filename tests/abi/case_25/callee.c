/* Auto-generated ABI callee (seed=5004) */
#include "abi_common.h"

static void abi_variadic_mix_check_copy(va_list ap_copy) {
    double c_0 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_0) != (-338.90625000)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_0 expected=%.8f actual=%.8f\n", (double)(-338.90625000), (double)(c_0));
        exit(1);
    }
    double c_1 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_1) != (892.35937500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_1 expected=%.8f actual=%.8f\n", (double)(892.35937500), (double)(c_1));
        exit(1);
    }
    const char *c_2 = va_arg(ap_copy, const char *);
    g_abi_checks++;
    if (!c_2 || strcmp(c_2, "vstr_5004_2") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_2 expected=vstr_5004_2 actual=%s\n", c_2 ? c_2 : "NULL");
        exit(1);
    }
    double c_3 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_3) != (-901.35937500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_3 expected=%.8f actual=%.8f\n", (double)(-901.35937500), (double)(c_3));
        exit(1);
    }
    double c_4 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_4) != (-493.14062500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_4 expected=%.8f actual=%.8f\n", (double)(-493.14062500), (double)(c_4));
        exit(1);
    }
    const char *c_5 = va_arg(ap_copy, const char *);
    g_abi_checks++;
    if (!c_5 || strcmp(c_5, "vstr_5004_5") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_5 expected=vstr_5004_5 actual=%s\n", c_5 ? c_5 : "NULL");
        exit(1);
    }
    int32_t c_6 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_6) != ((int32_t)(-114472910))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_6 expected=%d actual=%d\n", (int)((int32_t)(-114472910)), (int)(c_6));
        exit(1);
    }
    double c_7 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_7) != (960.96875000)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_7 expected=%.8f actual=%.8f\n", (double)(960.96875000), (double)(c_7));
        exit(1);
    }
    int64_t c_8 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_8) != ((int64_t)(91926160030620119LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_8 expected=%lld actual=%lld\n", (long long)((int64_t)(91926160030620119LL)), (long long)(c_8));
        exit(1);
    }
    int64_t c_9 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_9) != ((int64_t)(23111732993862649LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_9 expected=%lld actual=%lld\n", (long long)((int64_t)(23111732993862649LL)), (long long)(c_9));
        exit(1);
    }
    int32_t c_10 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_10) != ((int32_t)(961084643))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_10 expected=%d actual=%d\n", (int)((int32_t)(961084643)), (int)(c_10));
        exit(1);
    }
    double c_11 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_11) != (-819.31250000)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_11 expected=%.8f actual=%.8f\n", (double)(-819.31250000), (double)(c_11));
        exit(1);
    }
    double c_12 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_12) != (450.82812500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_12 expected=%.8f actual=%.8f\n", (double)(450.82812500), (double)(c_12));
        exit(1);
    }
    int64_t c_13 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_13) != ((int64_t)(-115562507854159597LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_13 expected=%lld actual=%lld\n", (long long)((int64_t)(-115562507854159597LL)), (long long)(c_13));
        exit(1);
    }
    double c_14 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_14) != (-338.26562500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_14 expected=%.8f actual=%.8f\n", (double)(-338.26562500), (double)(c_14));
        exit(1);
    }
    int64_t c_15 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_15) != ((int64_t)(197941356981011002LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_15 expected=%lld actual=%lld\n", (long long)((int64_t)(197941356981011002LL)), (long long)(c_15));
        exit(1);
    }
    double c_16 = va_arg(ap_copy, double);
    g_abi_checks++;
    if ((c_16) != (-199.67187500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_16 expected=%.8f actual=%.8f\n", (double)(-199.67187500), (double)(c_16));
        exit(1);
    }
    int32_t c_17 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_17) != ((int32_t)(269520010))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_17 expected=%d actual=%d\n", (int)((int32_t)(269520010)), (int)(c_17));
        exit(1);
    }
    int32_t c_18 = (int32_t)va_arg(ap_copy, int);
    g_abi_checks++;
    if ((c_18) != ((int32_t)(-485059228))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_18 expected=%d actual=%d\n", (int)((int32_t)(-485059228)), (int)(c_18));
        exit(1);
    }
    int64_t c_19 = (int64_t)va_arg(ap_copy, long long);
    g_abi_checks++;
    if ((c_19) != ((int64_t)(-241031900795903588LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix_copy side=callee param=va_19 expected=%lld actual=%lld\n", (long long)((int64_t)(-241031900795903588LL)), (long long)(c_19));
        exit(1);
    }
}

int64_t abi_variadic_mix(const char *fmt, int32_t f_tag, double f_d0, int64_t f_q0, double f_d1, ...) {
    (void)fmt;
    g_abi_checks++;
    if ((f_tag) != ((int32_t)(299804780))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=f_tag expected=%d actual=%d\n", (int)((int32_t)(299804780)), (int)(f_tag));
        exit(1);
    }
    g_abi_checks++;
    if ((f_d0) != (601.25000000)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=f_d0 expected=%.8f actual=%.8f\n", (double)(601.25000000), (double)(f_d0));
        exit(1);
    }
    g_abi_checks++;
    if ((f_q0) != ((int64_t)(-151716796203474035LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=f_q0 expected=%lld actual=%lld\n", (long long)((int64_t)(-151716796203474035LL)), (long long)(f_q0));
        exit(1);
    }
    g_abi_checks++;
    if ((f_d1) != (-512.89062500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=f_d1 expected=%.8f actual=%.8f\n", (double)(-512.89062500), (double)(f_d1));
        exit(1);
    }
    va_list ap, ap2;
    va_start(ap, f_d1);
    va_copy(ap2, ap);
    double v_0 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_0) != (-338.90625000)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_0 expected=%.8f actual=%.8f\n", (double)(-338.90625000), (double)(v_0));
        exit(1);
    }
    double v_1 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_1) != (892.35937500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_1 expected=%.8f actual=%.8f\n", (double)(892.35937500), (double)(v_1));
        exit(1);
    }
    const char *v_2 = va_arg(ap, const char *);
    g_abi_checks++;
    if (!v_2 || strcmp(v_2, "vstr_5004_2") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_2 expected=vstr_5004_2 actual=%s\n", v_2 ? v_2 : "NULL");
        exit(1);
    }
    double v_3 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_3) != (-901.35937500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_3 expected=%.8f actual=%.8f\n", (double)(-901.35937500), (double)(v_3));
        exit(1);
    }
    double v_4 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_4) != (-493.14062500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_4 expected=%.8f actual=%.8f\n", (double)(-493.14062500), (double)(v_4));
        exit(1);
    }
    const char *v_5 = va_arg(ap, const char *);
    g_abi_checks++;
    if (!v_5 || strcmp(v_5, "vstr_5004_5") != 0) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_5 expected=vstr_5004_5 actual=%s\n", v_5 ? v_5 : "NULL");
        exit(1);
    }
    int32_t v_6 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_6) != ((int32_t)(-114472910))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_6 expected=%d actual=%d\n", (int)((int32_t)(-114472910)), (int)(v_6));
        exit(1);
    }
    double v_7 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_7) != (960.96875000)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_7 expected=%.8f actual=%.8f\n", (double)(960.96875000), (double)(v_7));
        exit(1);
    }
    int64_t v_8 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_8) != ((int64_t)(91926160030620119LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_8 expected=%lld actual=%lld\n", (long long)((int64_t)(91926160030620119LL)), (long long)(v_8));
        exit(1);
    }
    int64_t v_9 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_9) != ((int64_t)(23111732993862649LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_9 expected=%lld actual=%lld\n", (long long)((int64_t)(23111732993862649LL)), (long long)(v_9));
        exit(1);
    }
    int32_t v_10 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_10) != ((int32_t)(961084643))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_10 expected=%d actual=%d\n", (int)((int32_t)(961084643)), (int)(v_10));
        exit(1);
    }
    double v_11 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_11) != (-819.31250000)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_11 expected=%.8f actual=%.8f\n", (double)(-819.31250000), (double)(v_11));
        exit(1);
    }
    double v_12 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_12) != (450.82812500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_12 expected=%.8f actual=%.8f\n", (double)(450.82812500), (double)(v_12));
        exit(1);
    }
    int64_t v_13 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_13) != ((int64_t)(-115562507854159597LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_13 expected=%lld actual=%lld\n", (long long)((int64_t)(-115562507854159597LL)), (long long)(v_13));
        exit(1);
    }
    double v_14 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_14) != (-338.26562500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_14 expected=%.8f actual=%.8f\n", (double)(-338.26562500), (double)(v_14));
        exit(1);
    }
    int64_t v_15 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_15) != ((int64_t)(197941356981011002LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_15 expected=%lld actual=%lld\n", (long long)((int64_t)(197941356981011002LL)), (long long)(v_15));
        exit(1);
    }
    double v_16 = va_arg(ap, double);
    g_abi_checks++;
    if ((v_16) != (-199.67187500)) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_16 expected=%.8f actual=%.8f\n", (double)(-199.67187500), (double)(v_16));
        exit(1);
    }
    int32_t v_17 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_17) != ((int32_t)(269520010))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_17 expected=%d actual=%d\n", (int)((int32_t)(269520010)), (int)(v_17));
        exit(1);
    }
    int32_t v_18 = (int32_t)va_arg(ap, int);
    g_abi_checks++;
    if ((v_18) != ((int32_t)(-485059228))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_18 expected=%d actual=%d\n", (int)((int32_t)(-485059228)), (int)(v_18));
        exit(1);
    }
    int64_t v_19 = (int64_t)va_arg(ap, long long);
    g_abi_checks++;
    if ((v_19) != ((int64_t)(-241031900795903588LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=callee param=va_19 expected=%lld actual=%lld\n", (long long)((int64_t)(-241031900795903588LL)), (long long)(v_19));
        exit(1);
    }
    abi_variadic_mix_check_copy(ap2);
    va_end(ap2);
    va_end(ap);
    return (int64_t)(-252967316322428001LL);
}

