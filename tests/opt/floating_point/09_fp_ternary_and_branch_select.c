// Floating-point ternary conditional expressions (`cond ? fp_a : fp_b`) with -0.0, NaN,
// float/double promotion, and min/max clamping idioms (`x < y ? x : y` when one operand is NaN!).
#include <math.h>
#include <stdint.h>
#include <stdio.h>

static volatile double g_zero = 0.0;

union D64 {
    double   d;
    uint64_t u;
};

__attribute__((noinline))
static double select_min_c(double x, double y) {
    // When x is NaN, `x < y` is FALSE (0), so `x < y ? x : y` MUST return `y`!
    // When y is NaN, `x < y` is FALSE (0), so `x < y ? x : y` MUST return `y` (NaN)!
    // Replacing `x < y ? x : y` blindly with `minsd` with swapped operand order breaks NaN asymmetry!
    return (x < y) ? x : y;
}

__attribute__((noinline))
static double nested_fp_select(int k, double a, double b, float c, float d) {
    return (k > 0) ? ((k & 1) ? a : b) : ((k == 0) ? (double)c : (double)d);
}

int main(void) {
    double z = g_zero;
    double nz = -z;
    double nan_v = 0.0 / z;

    // 1. Asymmetry of `x < y ? x : y` on NaN:
    double r_nan_first = select_min_c(nan_v, 5.0);
    if (r_nan_first != 5.0) {
        printf("FAIL 09_fp_ternary_and_branch_select nan first got=%g\n", r_nan_first);
        return 1;
    }
    double r_nan_second = select_min_c(5.0, nan_v);
    if (!__builtin_isnan(r_nan_second)) {
        printf("FAIL 09_fp_ternary_and_branch_select nan second got=%g\n", r_nan_second);
        return 2;
    }

    // 2. Asymmetry of `x < y ? x : y` on (-0.0, +0.0): `-0.0 < +0.0` is false -> returns second arg!
    double r_zero1 = select_min_c(nz, z);
    if (__builtin_signbit(r_zero1) != 0) {
        printf("FAIL 09_fp_ternary_and_branch_select (-0.0, +0.0) sign\n");
        return 3;
    }
    double r_zero2 = select_min_c(z, nz);
    if (__builtin_signbit(r_zero2) == 0) {
        printf("FAIL 09_fp_ternary_and_branch_select (+0.0, -0.0) sign\n");
        return 4;
    }

    uint64_t cks = 0;
    for (int k = -3; k <= 4; ++k) {
        double v = nested_fp_select(k, 12.5, -7.25, 3.5f, -9.75f);
        union D64 u;
        u.d = v;
        cks = cks * 131ULL ^ u.u;
    }

    printf("OK 09_fp_ternary_and_branch_select checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
