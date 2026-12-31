// Signed/unsigned integer <-> float/double conversions: truncation toward zero (`cvttsd2si` vs `cvtsd2si`!).
#include <stdint.h>
#include <stdio.h>

static volatile double g_one = 1.0;

__attribute__((noinline)) static int32_t d_to_i32(double d)   { return (int32_t)d; }
__attribute__((noinline)) static uint32_t d_to_u32(double d)  { return (uint32_t)d; }
__attribute__((noinline)) static int64_t d_to_i64(double d)   { return (int64_t)d; }
__attribute__((noinline)) static int32_t f_to_i32(float f)    { return (int32_t)f; }
__attribute__((noinline)) static double i32_u32_sum_d(int32_t a, uint32_t b) {
    return (double)a + (double)b;
}

int main(void) {
    double one = g_one;

    // Truncation toward zero on both positive and negative fractional inputs!
    if (d_to_i32(3.99 * one) != 3 || d_to_i32(-3.99 * one) != -3) return 1;
    if (d_to_i32(0.99 * one) != 0 || d_to_i32(-0.99 * one) != 0) return 2;
    if (f_to_i32(7.875f * (float)one) != 7 || f_to_i32(-7.875f * (float)one) != -7) return 3;

    // uint32_t above INT32_MAX (0x80000000u..0xFFFFFFFFu)
    uint32_t u_hi = d_to_u32(3000000000.75 * one);
    if (u_hi != 3000000000u) {
        printf("FAIL 06_i32_u32_i64_fp_trunc_towards_zero u_hi=%u\n", u_hi);
        return 4;
    }
    uint32_t u_max = d_to_u32(4294967295.9 * one);
    if (u_max != 4294967295u) {
        printf("FAIL 06_i32_u32_i64_fp_trunc_towards_zero u_max=%u\n", u_max);
        return 5;
    }

    int64_t s64_neg = d_to_i64(-1099511627775.875 * one);
    if (s64_neg != -1099511627775LL) {
        printf("FAIL 06_i32_u32_i64_fp_trunc_towards_zero s64_neg=%lld\n", (long long)s64_neg);
        return 6;
    }

    double sum = i32_u32_sum_d(-1000000000, 3500000000u);
    if (sum != 2500000000.0) {
        printf("FAIL 06_i32_u32_i64_fp_trunc_towards_zero sum=%.17g\n", sum);
        return 7;
    }

    uint64_t cks = (uint64_t)u_hi ^ ((uint64_t)u_max << 16) ^ (uint64_t)s64_neg ^ (uint64_t)sum;
    printf("OK 06_i32_u32_i64_fp_trunc_towards_zero checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
