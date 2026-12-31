// IEEE-754 NaN ordered vs unordered comparison & branch-inversion trap:
// For x = NaN: `x == x` is 0, `x != x` is 1, `x < 1.0` is 0, `x >= 1.0` is 0,
// `!(x < 1.0)` is 1 (MUST NOT be rewritten to `x >= 1.0`!), `!(x == 1.0)` is 1.
#include <math.h>
#include <stdint.h>
#include <stdio.h>

static volatile double g_zero = 0.0;

__attribute__((noinline))
static uint32_t eval_nan_predicates_f64(double x, double y) {
    uint32_t m = 0;
    if (x == y)     m |= 1u << 0;
    if (x != y)     m |= 1u << 1;
    if (x <  y)     m |= 1u << 2;
    if (x <= y)     m |= 1u << 3;
    if (x >  y)     m |= 1u << 4;
    if (x >= y)     m |= 1u << 5;
    if (!(x <  y))  m |= 1u << 6;
    if (!(x <= y))  m |= 1u << 7;
    if (!(x >  y))  m |= 1u << 8;
    if (!(x >= y))  m |= 1u << 9;
    if (!(x == y))  m |= 1u << 10;
    if (!(x != y))  m |= 1u << 11;
    if (__builtin_isnan(x))          m |= 1u << 12;
    if (__builtin_isunordered(x, y)) m |= 1u << 13;
    return m;
}

__attribute__((noinline))
static uint32_t eval_nan_predicates_f32(float x, float y) {
    uint32_t m = 0;
    if (x == y)    m |= 1u << 0;
    if (x != y)    m |= 1u << 1;
    if (x <  y)    m |= 1u << 2;
    if (x >= y)    m |= 1u << 3;
    if (!(x < y))  m |= 1u << 4;
    if (!(x >= y)) m |= 1u << 5;
    return m;
}

int main(void) {
    double z = g_zero;
    double nan64 = 0.0 / z;
    float  nan32 = (float)nan64;

    // 1. NaN vs 1.0:
    // Ordered ==, <, <=, >, >= are ALL 0; != is 1 (bit 1);
    // !(x<y), !(x<=y), !(x>y), !(x>=y), !(x==y) are ALL 1 (bits 6..10); !(x!=y) is 0;
    // isnan=1 (bit 12), isunordered=1 (bit 13).
    uint32_t m1 = eval_nan_predicates_f64(nan64, 1.0);
    uint32_t exp1 = (1u << 1) | (1u << 6) | (1u << 7) | (1u << 8) | (1u << 9) | (1u << 10)
                  | (1u << 12) | (1u << 13);
    if (m1 != exp1) {
        printf("FAIL 02_nan_ordered_unordered_cmp nan vs 1.0 got=0x%x exp=0x%x\n", m1, exp1);
        return 1;
    }

    // 2. 1.0 vs NaN (NaN on RHS!)
    uint32_t m2 = eval_nan_predicates_f64(1.0, nan64);
    uint32_t exp2 = (1u << 1) | (1u << 6) | (1u << 7) | (1u << 8) | (1u << 9) | (1u << 10)
                  | (1u << 13);
    if (m2 != exp2) {
        printf("FAIL 02_nan_ordered_unordered_cmp 1.0 vs nan got=0x%x exp=0x%x\n", m2, exp2);
        return 2;
    }

    // 3. NaN vs NaN (self-comparison!)
    uint32_t m3 = eval_nan_predicates_f64(nan64, nan64);
    if (m3 != exp1) {
        printf("FAIL 02_nan_ordered_unordered_cmp nan vs nan got=0x%x exp=0x%x\n", m3, exp1);
        return 3;
    }

    // 4. float NaN vs 2.0f
    uint32_t mf = eval_nan_predicates_f32(nan32, 2.0f);
    uint32_t expf = (1u << 1) | (1u << 4) | (1u << 5);
    if (mf != expf) {
        printf("FAIL 02_nan_ordered_unordered_cmp f32 got=0x%x exp=0x%x\n", mf, expf);
        return 4;
    }

    uint64_t cks = (uint64_t)m1 | ((uint64_t)m2 << 16) | ((uint64_t)m3 << 32) | ((uint64_t)mf << 48);
    printf("OK 02_nan_ordered_unordered_cmp checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
