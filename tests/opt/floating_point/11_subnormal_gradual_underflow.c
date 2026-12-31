// IEEE-754 gradual underflow & subnormal (denormal) arithmetic:
// Verifies subnormal constants and runtime subnormals are NOT flushed to zero (no implicit FTZ/DAZ).
#include <stdint.h>
#include <stdio.h>

static volatile double g_half = 0.5;

union D64 {
    double   d;
    uint64_t u;
};

__attribute__((noinline))
static double step_into_subnormal(double min_normal, double scale) {
    return min_normal * scale;
}

__attribute__((noinline))
static double rescale_up(double sub, double factor) {
    return sub * factor;
}

int main(void) {
    double half = g_half;
    // Smallest positive normal binary64: 2^-1022 (0x0010000000000000)
    union D64 mn;
    mn.u = 0x0010000000000000ULL;

    double sub1 = step_into_subnormal(mn.d, half); // 2^-1023 (subnormal: 0x0008000000000000)
    union D64 sb;
    sb.d = sub1;
    if (sub1 == 0.0 || sb.u != 0x0008000000000000ULL) {
        printf("FAIL 11_subnormal_gradual_underflow sub1=0x%016llx\n", (unsigned long long)sb.u);
        return 1;
    }

    // Smallest positive subnormal binary64: 2^-1074 (0x0000000000000001)
    union D64 min_sub;
    min_sub.u = 0x0000000000000001ULL;
    double up = rescale_up(min_sub.d, 16.0);
    union D64 up_b;
    up_b.d = up;
    if (up_b.u != 0x0000000000000010ULL || min_sub.d == 0.0) {
        printf("FAIL 11_subnormal_gradual_underflow min_sub*16=0x%016llx\n",
               (unsigned long long)up_b.u);
        return 2;
    }

    uint64_t cks = sb.u ^ up_b.u ^ 0x5B00ULL;
    printf("OK 11_subnormal_gradual_underflow checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
