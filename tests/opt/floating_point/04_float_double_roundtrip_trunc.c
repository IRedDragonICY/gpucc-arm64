// `double -> float -> double` round-trip truncation trap:
// `(double)(float)x` MUST NOT be folded to `x` when `x` has mantissa bits beyond 24-bit float
// or exponent outside binary32 range!
#include <math.h>
#include <stdint.h>
#include <stdio.h>

static volatile double g_scale = 1.0;

union D64 {
    double   d;
    uint64_t u;
};

__attribute__((noinline))
static double roundtrip_f64_f32_f64(double x) {
    float f = (float)x;
    return (double)f;
}

__attribute__((noinline))
static float roundtrip_f32_f64_f32(float x) {
    // Conversely, float -> double -> float IS lossless for all finite floats!
    double d = (double)x;
    return (float)d;
}

int main(void) {
    double s = g_scale;

    // 1. 2^24 + 1 = 16777217.0 is exact in double, but rounds-to-even to 16777216.0 in float!
    double x1 = 16777217.0 * s;
    double r1 = roundtrip_f64_f32_f64(x1);
    if (r1 != 16777216.0 || r1 == x1) {
        printf("FAIL 04_float_double_roundtrip_trunc r1=%.17g\n", r1);
        return 1;
    }

    // 2. 1.0 + 2^-25 is exact in double, rounds to 1.0 in float!
    double x2 = (1.0 + 2.98023223876953125e-8) * s; // 1 + 2^-25
    double r2 = roundtrip_f64_f32_f64(x2);
    if (r2 != 1.0 || r2 == x2) {
        printf("FAIL 04_float_double_roundtrip_trunc r2=%.17g\n", r2);
        return 2;
    }

    // 3. 1e100 overflows float to +Inf, so (double)(float)1e100 == +Inf!
    double x3 = 1.0e100 * s;
    double r3 = roundtrip_f64_f32_f64(x3);
    if (!__builtin_isinf(r3)) {
        printf("FAIL 04_float_double_roundtrip_trunc r3=%.17g\n", r3);
        return 3;
    }

    // 4. 1e-60 underflows float to +0.0!
    double x4 = 1.0e-60 * s;
    double r4 = roundtrip_f64_f32_f64(x4);
    if (r4 != 0.0) {
        printf("FAIL 04_float_double_roundtrip_trunc r4=%.17g\n", r4);
        return 4;
    }

    float f_orig = 3.1415927f * (float)s;
    float f_back = roundtrip_f32_f64_f32(f_orig);
    if (f_back != f_orig) {
        printf("FAIL 04_float_double_roundtrip_trunc lossless f32\n");
        return 5;
    }

    union D64 b1, b2;
    b1.d = r1;
    b2.d = r2;
    uint64_t cks = b1.u ^ (b2.u >> 7);
    printf("OK 04_float_double_roundtrip_trunc checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
