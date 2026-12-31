// EXTRA_SOURCES: helpers/variadic_abi_helper.c
// Cross-TU System V AMD64 variadic (`va_list`, `va_arg`, `va_copy`) torture:
// Crosses BOTH the 6-GP register save area boundary (`gp_offset == 48`) AND the 8-XMM
// register save area boundary (`fp_offset == 176`) into stack overflow arguments!
#include <stdint.h>
#include <stdio.h>
#include "helpers/variadic_abi_helper.h"

static volatile int g_seed = 1;

int main(void) {
    int s = g_seed;
    int32_t box1 = 11 * s;
    int32_t box2 = 23 * s;
    struct VarPair vp1 = {5 * s, 9 * s};
    struct VarPair vp2 = {-3 * s, 17 * s};

    // 8 GP variadic items (+1 fixed `fmt` = 9 GP total -> 3 overflow on stack!)
    // 10 FP variadic items (-> 2 overflow on stack!)
    double got = xtu_variadic_accumulate(
        "idLidpidsdddddLdsd",
        10 * s,          // i (GP2)
        1.5,             // d (XMM0)
        200LL * s,       // L (GP3)
        -7 * s,          // i (GP4)
        2.25,            // d (XMM1)
        &box1,           // p (GP5)
        30 * s,          // i (GP6 -> last GP reg!)
        3.75,            // d (XMM2)
        vp1,             // s (8B INTEGER -> overflows GP to stack!)
        4.5,             // d (XMM3)
        5.5,             // d (XMM4)
        6.5,             // d (XMM5)
        7.5,             // d (XMM6)
        8.5,             // d (XMM7 -> last XMM reg!)
        400LL * s,       // L (overflow stack)
        9.25,            // d (overflows XMM to stack!)
        vp2,             // s (overflow stack)
        10.5             // d (overflow stack)
    );

    // Note also default float->double promotion check
    float f_small = 1.25f * (float)s;
    double got_prom = xtu_variadic_accumulate("dp", f_small, &box2);

    double exp = 10.0 + 1.5 * 2.0 + 200.0 * 0.5 + (-7.0) + 2.25 * 2.0 + 11.0 * 3.0
               + 30.0 + 3.75 * 2.0 + (5.0 + 9.0) + (4.5 + 5.5 + 6.5 + 7.5 + 8.5) * 2.0
               + 400.0 * 0.5 + 9.25 * 2.0 + (-3.0 + 17.0) + 10.5 * 2.0;
    double exp_prom = 1.25 * 2.0 + 23.0 * 3.0;

    if (got != exp || got_prom != exp_prom) {
        printf("FAIL 13_multi_tu_variadic_gp_xmm got=%.17g exp=%.17g prom=%.17g\n",
               got, exp, got_prom);
        return 1;
    }

    uint64_t cks = (uint64_t)(got * 16.0) ^ ((uint64_t)(got_prom * 16.0) << 20);
    printf("OK 13_multi_tu_variadic_gp_xmm checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
