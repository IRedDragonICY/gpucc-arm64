// Strict IEEE-754 floating-point non-associativity under default -O2/-O3 (without -ffast-math):
// `(1e16 + -1e16) + 1.0 == 1.0` whereas `1e16 + (-1e16 + 1.0) == 0.0`!
#include <stdint.h>
#include <stdio.h>

static volatile double g_one = 1.0;

__attribute__((noinline))
static double assoc_left(double big, double neg_big, double small) {
    return (big + neg_big) + small;
}

__attribute__((noinline))
static double assoc_right(double big, double neg_big, double small) {
    return big + (neg_big + small);
}

__attribute__((noinline))
static float assoc_f32_left(float big, float neg_big, float small) {
    return (big + neg_big) + small;
}

__attribute__((noinline))
static float assoc_f32_right(float big, float neg_big, float small) {
    return big + (neg_big + small);
}

__attribute__((noinline))
static double no_cancel_div_self(double x, double y) {
    // `(x * y) / y` when x = 1e300, y = 1e300 overflows `x * y` to +Inf; Inf / 1e300 == +Inf (NOT x!).
    return (x * y) / y;
}

int main(void) {
    double one = g_one;
    double big = 1.0e16 * one;
    double dl = assoc_left(big, -big, one);
    double dr = assoc_right(big, -big, one);
    if (dl != 1.0 || dr != 0.0) {
        printf("FAIL 03_strict_non_associativity f64 dl=%.17g dr=%.17g\n", dl, dr);
        return 1;
    }

    float fone = (float)one;
    float fbig = 33554432.0f * fone; // 2^25: ULP is 2.0f on both sides, so -2^25 + 1.0f == -2^25!
    float fl = assoc_f32_left(fbig, -fbig, fone);
    float fr = assoc_f32_right(fbig, -fbig, fone);
    if (fl != 1.0f || fr != 0.0f) {
        printf("FAIL 03_strict_non_associativity f32 fl=%g fr=%g\n", (double)fl, (double)fr);
        return 2;
    }

    double inf_res = no_cancel_div_self(1.0e300 * one, 1.0e300 * one);
    if (!__builtin_isinf(inf_res)) {
        printf("FAIL 03_strict_non_associativity (1e300*1e300)/1e300=%g\n", inf_res);
        return 3;
    }

    uint64_t cks = ((uint64_t)(dl == 1.0) << 12) | ((uint64_t)(dr == 0.0) << 8)
                 | ((uint64_t)(fl == 1.0f) << 4) | (uint64_t)__builtin_isinf(inf_res);
    printf("OK 03_strict_non_associativity checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
