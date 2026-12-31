/* Auto-generated System V AMD64 Cross-ABI test header (seed=6004) */
#ifndef ABI_COMMON_H
#define ABI_COMMON_H
#include <stdint.h>
#include <stddef.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern int g_abi_checks;

typedef struct SCbMix_s {
    float a;
    int32_t i;
    float b;
    float c;
} SCbMix;

typedef struct SCbLarge_s {
    uint64_t a;
    double b;
    int64_t c;
    double d;
    uint64_t e;
    double f;
    int32_t g;
    float h;
    int64_t k;
} SCbLarge;

typedef SCbMix (*cb_small_fn)(int32_t a, SCbMix m, double d, SCbLarge l, float f);
typedef SCbLarge (*cb_large_fn)(SCbLarge l, int64_t k, SCbMix m, double d);
SCbMix abi_callback_dispatch(cb_small_fn cb1, cb_large_fn cb2, int32_t token, double scale);

#endif /* ABI_COMMON_H */
