// IEEE-754 signed zero (+0.0 vs -0.0) preservation across +, -, *, /, copysign, signbit.
// Catches unsound algebraic simplifications like `x + 0.0 -> x` (breaks -0.0 + +0.0 == +0.0!),
// `x - 0.0 -> x` vs `0.0 - x -> -x`, or `x * 0.0 -> 0.0` (loses negative sign when x < 0!).
#include <math.h>
#include <stdint.h>
#include <stdio.h>

static volatile double g_dzero = 0.0;

union Bits64 {
    double   d;
    uint64_t u;
};

static int is_neg_zero(double v) {
    union Bits64 b;
    b.d = v;
    return b.u == 0x8000000000000000ULL;
}

static int is_pos_zero(double v) {
    union Bits64 b;
    b.d = v;
    return b.u == 0x0000000000000000ULL;
}

__attribute__((noinline))
static double add_pos_zero(double x) {
    return x + 0.0;
}

__attribute__((noinline))
static double add_neg_zero(double x) {
    return x + (-0.0);
}

__attribute__((noinline))
static double mul_by_pos_five(double x) {
    return x * 5.0;
}

__attribute__((noinline))
static double mul_by_zero(double x) {
    return x * 0.0;
}

int main(void) {
    double pz = g_dzero;
    double nz = -pz;

    // +0.0 == -0.0 must compare equal, yet have distinct sign bits!
    if (!(pz == nz) || (pz != nz)) {
        printf("FAIL 01_signed_zero_copysign equality\n");
        return 1;
    }
    if (!is_pos_zero(pz) || !is_neg_zero(nz)) {
        printf("FAIL 01_signed_zero_copysign bit pattern\n");
        return 2;
    }

    // IEEE-754 round-to-nearest-even: (-0.0) + (+0.0) == +0.0, whereas (-0.0) + (-0.0) == -0.0!
    if (!is_pos_zero(add_pos_zero(nz))) {
        printf("FAIL 01_signed_zero_copysign -0.0 + +0.0 must be +0.0\n");
        return 3;
    }
    if (!is_neg_zero(add_neg_zero(nz))) {
        printf("FAIL 01_signed_zero_copysign -0.0 + -0.0 must be -0.0\n");
        return 4;
    }

    // -0.0 * 5.0 == -0.0; copysign(1.0, -0.0 * 5.0) == -1.0
    double prod = mul_by_pos_five(nz);
    if (!is_neg_zero(prod) || copysign(1.0, prod) != -1.0) {
        printf("FAIL 01_signed_zero_copysign -0.0 * 5.0\n");
        return 5;
    }

    // (-7.5) * (+0.0) == -0.0! Folding `x * 0.0 -> +0.0` loses sign!
    double mneg = mul_by_zero(-7.5 + pz);
    if (!is_neg_zero(mneg) || !__builtin_signbit(mneg)) {
        printf("FAIL 01_signed_zero_copysign -7.5 * 0.0 must be -0.0\n");
        return 6;
    }

    uint64_t cks = 0x8000000000000001ULL ^ (uint64_t)(copysign(10.0, nz) == -10.0);
    printf("OK 01_signed_zero_copysign checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
