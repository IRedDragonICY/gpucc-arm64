// `uint64_t <-> double` and `uint64_t <-> float` conversions across the INT64_MAX (`2^63`) boundary!
// x86-64 lacks native unsigned 64-bit `cvtsi2sd`/`cvttsd2si` (without AVX-512), so compilers emit
// a two-path branch around bit 63 (`0x8000000000000000ULL`). Tests both paths thoroughly!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static double u64_to_f64(uint64_t u) {
    return (double)u;
}

__attribute__((noinline))
static uint64_t f64_to_u64(double d) {
    return (uint64_t)d;
}

__attribute__((noinline))
static float u64_to_f32(uint64_t u) {
    return (float)u;
}

__attribute__((noinline))
static uint64_t f32_to_u64(float f) {
    return (uint64_t)f;
}

int main(void) {
    uint64_t s = (uint64_t)g_seed;

    // All values below have <= 53 significant bits and < 2^64, so uint64_t -> double -> uint64_t is EXACT!
    static const uint64_t exact_f64_cases[] = {
        0ULL,
        1ULL,
        42ULL,
        0x001FFFFFFFFFFFFFULL, // 2^53 - 1
        0x7FFFFFFFFFFFFC00ULL, // just below 2^63 (exact in double)
        0x8000000000000000ULL, // 2^63 (MSB = 1!)
        0x8000000000000800ULL, // 2^63 + 2048 (1 ULP above 2^63 in double)
        0xA5A5A5A5A5A5A000ULL, // high bit 1, mid pattern
        0xC000000000000000ULL, // 3 * 2^62
        0xFFFFFFFFFFFFF800ULL  // largest double strictly < 2^64: 2^64 - 2048!
    };

    uint64_t cks = 0;
    for (size_t i = 0; i < sizeof(exact_f64_cases) / sizeof(exact_f64_cases[0]); ++i) {
        uint64_t orig = exact_f64_cases[i] * s;
        double d = u64_to_f64(orig);
        if (orig >= 0x8000000000000000ULL && d <= 0.0) {
            printf("FAIL 05_u64_fp_conversions_high_bit negative double for 0x%llx -> %g\n",
                   (unsigned long long)orig, d);
            return 1;
        }
        uint64_t back = f64_to_u64(d);
        if (back != orig) {
            printf("FAIL 05_u64_fp_conversions_high_bit f64 idx=%zu orig=0x%016llx back=0x%016llx\n",
                   i, (unsigned long long)orig, (unsigned long long)back);
            return 2;
        }
        cks = cks * 131ULL ^ back;
    }

    // Fractional double > 2^63 must truncate toward zero when converted to uint64_t
    double hi_frac = (double)(0x8000000000000000ULL * s) + 2048.0;
    if (f64_to_u64(hi_frac) != 0x8000000000000800ULL) {
        printf("FAIL 05_u64_fp_conversions_high_bit hi_frac\n");
        return 3;
    }

    // Exact binary32 float values above 2^63 (< 2^64)
    static const uint64_t exact_f32_cases[] = {
        0ULL,
        16777215ULL,           // 2^24 - 1
        0x8000000000000000ULL, // 2^63
        0xC000000000000000ULL, // 1.5 * 2^63
        0xFFFFFE0000000000ULL  // (2^23 - 1) * 2^41, exact in float & < 2^64
    };
    for (size_t i = 0; i < sizeof(exact_f32_cases) / sizeof(exact_f32_cases[0]); ++i) {
        uint64_t orig = exact_f32_cases[i] * s;
        float f = u64_to_f32(orig);
        uint64_t back = f32_to_u64(f);
        if (back != orig) {
            printf("FAIL 05_u64_fp_conversions_high_bit f32 idx=%zu orig=0x%016llx back=0x%016llx\n",
                   i, (unsigned long long)orig, (unsigned long long)back);
            return 4;
        }
        cks = cks * 257ULL ^ back;
    }

    printf("OK 05_u64_fp_conversions_high_bit checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
