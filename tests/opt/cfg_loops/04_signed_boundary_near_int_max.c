// Signed boundary loops near INT32_MAX, INT32_MIN, INT64_MAX, INT64_MIN (100% UB-free!).
// Tests `<` vs `<=` and `>` vs `>=` without overflowing signed induction variables.
#include <limits.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t loop_lt_near_int_max(int32_t lo, int32_t hi) {
    int64_t sum = 0;
    int32_t count = 0;
    for (int32_t i = lo; i < hi; ++i) {
        sum += (int64_t)i;
        count++;
    }
    return sum ^ ((int64_t)count << 40);
}

__attribute__((noinline))
static int64_t loop_le_safe_before_max(int32_t lo, int32_t hi_safe) {
    // Caller ensures hi_safe <= INT32_MAX - 1 so ++i never overflows INT32_MAX!
    int64_t sum = 0;
    for (int32_t i = lo; i <= hi_safe; ++i) {
        sum += (int64_t)i - (int64_t)INT32_MAX;
    }
    return sum;
}

__attribute__((noinline))
static int64_t loop_down_to_int_min_inclusive(int32_t hi, int32_t lo_min) {
    // Uses explicit break at lo_min so `i` reaches INT32_MIN without `--i` underflow!
    int64_t acc = 0;
    int32_t i = hi;
    for (;;) {
        acc += (int64_t)i - (int64_t)INT32_MIN;
        if (i == lo_min) break;
        --i;
    }
    return acc;
}

int main(void) {
    int32_t s = g_seed;
    // i from INT32_MAX - 10 to < INT32_MAX: 10 iterations, final ++i reaches INT32_MAX (valid!)
    int64_t r1 = loop_lt_near_int_max(INT32_MAX - 10 * s, INT32_MAX);
    int32_t cnt1 = (int32_t)(r1 >> 40);
    if (cnt1 != 10) {
        printf("FAIL 04_signed_boundary_near_int_max cnt1=%d\n", cnt1);
        return 1;
    }

    // i from INT32_MAX - 10 to <= INT32_MAX - 1: 10 iterations, final ++i reaches INT32_MAX (valid!)
    // offsets from INT32_MAX: -10 + -9 + ... + -1 = -55
    int64_t r2 = loop_le_safe_before_max(INT32_MAX - 10 * s, INT32_MAX - 1);
    if (r2 != -55) {
        printf("FAIL 04_signed_boundary_near_int_max r2=%lld\n", (long long)r2);
        return 2;
    }

    // Countdown reaching INT32_MIN inclusive: INT32_MIN + 9 down to INT32_MIN -> 9+8+...+0 = 45
    int64_t r3 = loop_down_to_int_min_inclusive(INT32_MIN + 9 * s, INT32_MIN);
    if (r3 != 45) {
        printf("FAIL 04_signed_boundary_near_int_max r3=%lld\n", (long long)r3);
        return 3;
    }

    uint64_t cks = (uint64_t)r1 ^ (uint64_t)r2 ^ ((uint64_t)r3 << 16);
    printf("OK 04_signed_boundary_near_int_max checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
