// Ternary `?:` select vs branch/`cmov` hazard:
// 1. Pure nested ternaries safe for `cmov` select conversion.
// 2. Faulting unselected arm (`p != NULL ? *p : fallback`, `d != 0 ? x / d : fallback`) where
//    eagerly evaluating both arms for `cmov` causes SIGSEGV / SIGFPE!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t pure_nested_select(int a, int b, int64_t x, int64_t y, int64_t z, int64_t w) {
    return (a > b) ? ((a > 0) ? x : y) : ((b < 0) ? z : w);
}

__attribute__((noinline))
static int64_t faulting_arm_select(const int32_t *maybe_null, int32_t denom, int32_t num) {
    int32_t v1 = (maybe_null != NULL) ? (*maybe_null * 3) : 77;
    int32_t v2 = (denom != 0) ? (num / denom) : -99;
    return (int64_t)v1 + (int64_t)v2;
}

int main(void) {
    int s = g_seed;
    uint64_t cks = 0;

    for (int a = -3; a <= 3; ++a) {
        for (int b = -3; b <= 3; ++b) {
            int64_t r = pure_nested_select(a * s, b * s, 101, 202, 303, 404);
            int64_t exp = (a > b) ? ((a > 0) ? 101 : 202) : ((b < 0) ? 303 : 404);
            if (r != exp) {
                printf("FAIL 17_ternary_select_cmov_hazards pure a=%d b=%d\n", a, b);
                return 1;
            }
            cks = cks * 131ULL + (uint64_t)r;
        }
    }

    // Both NULL pointer and zero denominator simultaneously!
    int64_t f0 = faulting_arm_select(NULL, s - 1, 500);
    if (f0 != 77 - 99) {
        printf("FAIL 17_ternary_select_cmov_hazards f0=%lld\n", (long long)f0);
        return 2;
    }

    int32_t cell = 15 * s;
    int64_t f1 = faulting_arm_select(&cell, 5 * s, 125 * s);
    if (f1 != 45 + 25) {
        printf("FAIL 17_ternary_select_cmov_hazards f1=%lld\n", (long long)f1);
        return 3;
    }

    cks ^= (uint64_t)f0 ^ ((uint64_t)f1 << 16);
    printf("OK 17_ternary_select_cmov_hazards checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
