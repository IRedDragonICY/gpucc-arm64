// IEEE-754 +Inf / -Inf arithmetic, signed reciprocals (`1.0 / +0.0`, `1.0 / -0.0`, `1.0 / -Inf`),
// and classification builtins (`isinf`, `isfinite`, `signbit`).
#include <math.h>
#include <stdint.h>
#include <stdio.h>

static volatile double g_zero = 0.0;

__attribute__((noinline))
static double recip(double x) {
    return 1.0 / x;
}

__attribute__((noinline))
static double inf_add_finite(double inf_v, double fin_v) {
    return inf_v + fin_v;
}

int main(void) {
    double pz = g_zero;
    double nz = -pz;

    double pinf = recip(pz);
    double ninf = recip(nz);

    if (!__builtin_isinf(pinf) || __builtin_signbit(pinf) != 0) {
        printf("FAIL 07_infinity_reciprocals_and_signs +Inf\n");
        return 1;
    }
    if (!__builtin_isinf(ninf) || __builtin_signbit(ninf) == 0) {
        printf("FAIL 07_infinity_reciprocals_and_signs -Inf\n");
        return 2;
    }
    if (__builtin_isfinite(pinf) || __builtin_isfinite(ninf) || !__builtin_isfinite(42.5)) {
        printf("FAIL 07_infinity_reciprocals_and_signs isfinite\n");
        return 3;
    }

    // 1.0 / +Inf == +0.0; 1.0 / -Inf == -0.0!
    double back_pz = recip(pinf);
    double back_nz = recip(ninf);
    if (back_pz != 0.0 || __builtin_signbit(back_pz) != 0) return 4;
    if (back_nz != 0.0 || __builtin_signbit(back_nz) == 0) return 5;

    // (+Inf) + (-Inf) -> NaN!
    double inf_diff = inf_add_finite(pinf, ninf);
    if (!__builtin_isnan(inf_diff)) {
        printf("FAIL 07_infinity_reciprocals_and_signs +Inf + -Inf must be NaN\n");
        return 6;
    }

    uint64_t cks = 0x7FF0000000000007ULL ^ (uint64_t)(pinf > 1.0e308) ^ ((uint64_t)(ninf < -1.0e308) << 4);
    printf("OK 07_infinity_reciprocals_and_signs checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
