#include <stdarg.h>
#include "variadic_abi_helper.h"

static double eval_vlist(const char *fmt, va_list ap) {
    double acc = 0.0;
    for (int k = 0; fmt[k] != '\0'; ++k) {
        char c = fmt[k];
        if (c == 'i') {
            int v = va_arg(ap, int);
            acc += (double)v;
        } else if (c == 'L') {
            int64_t v = va_arg(ap, int64_t);
            acc += (double)v * 0.5;
        } else if (c == 'd') {
            double v = va_arg(ap, double);
            acc += v * 2.0;
        } else if (c == 'p') {
            const int32_t *p = va_arg(ap, const int32_t *);
            acc += (double)(*p) * 3.0;
        } else if (c == 's') {
            struct VarPair vp = va_arg(ap, struct VarPair);
            acc += (double)(vp.x + vp.y);
        }
    }
    return acc;
}

double xtu_variadic_accumulate(const char *fmt, ...) {
    va_list ap, ap_copy;
    va_start(ap, fmt);
    va_copy(ap_copy, ap);

    double r1 = eval_vlist(fmt, ap);
    double r2 = eval_vlist(fmt, ap_copy);

    va_end(ap_copy);
    va_end(ap);
    return (r1 == r2) ? r1 : -999999.0;
}
