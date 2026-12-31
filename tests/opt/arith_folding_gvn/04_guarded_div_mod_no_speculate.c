// Guarded division & modulo short-circuit traps:
// `(d != 0 && (x / d) > 2)`, `(d == 0 || (x % d) == 0)`, `(d == 0 || d == -1) ? 0 : (INT_MIN / d)`.
// Catches illegal speculative hoisting, GVN hoisting, or select-to-cmov lowering causing SIGFPE!
#include <limits.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int guarded_and_div(int32_t x, int32_t d) {
    if (d != 0 && !(x == INT32_MIN && d == -1) && (x / d) > 2) {
        return 10 + (x / d);
    }
    return -5;
}

__attribute__((noinline))
static int guarded_or_mod(int32_t x, int32_t d) {
    if (d == 0 || (x == INT32_MIN && d == -1) || (x % d) == 0) {
        return 1;
    }
    return 0;
}

__attribute__((noinline))
static int64_t guarded_ternary_i64(int64_t x, int64_t d) {
    int64_t q = (d == 0 || (x == INT64_MIN && d == -1)) ? 777LL : (x / d);
    int64_t r = (d == 0 || (x == INT64_MIN && d == -1)) ? 888LL : (x % d);
    return q + r;
}

__attribute__((noinline))
static uint64_t guarded_loop_cse_trap(const int32_t *divs, int n, int32_t num) {
    uint64_t acc = 0;
    for (int i = 0; i < n; ++i) {
        int32_t d = divs[i];
        int32_t v = (d != 0 && !(num == INT32_MIN && d == -1)) ? (num / d + num % d) : 42;
        acc = acc * 131ULL + (uint64_t)(uint32_t)v;
    }
    return acc;
}

int main(void) {
    int zero = g_seed - 1;
    int neg1 = -g_seed;

    if (guarded_and_div(100, zero) != -5) return 1;
    if (guarded_and_div(INT32_MIN, neg1) != -5) return 2;
    if (guarded_and_div(20, 4) != 15) return 3;

    if (guarded_or_mod(100, zero) != 1) return 4;
    if (guarded_or_mod(INT32_MIN, neg1) != 1) return 5;
    if (guarded_or_mod(21, 7) != 1) return 6;
    if (guarded_or_mod(22, 7) != 0) return 7;

    if (guarded_ternary_i64(INT64_MIN, zero) != 1665LL) return 8;
    if (guarded_ternary_i64(INT64_MIN, (int64_t)neg1) != 1665LL) return 9;
    if (guarded_ternary_i64(103LL, 10LL) != 13LL) return 10;

    int32_t divs[8] = {0, -1, 2, 0, 7, -1, 0, 16};
    uint64_t h1 = guarded_loop_cse_trap(divs, 8, INT32_MIN);
    uint64_t h2 = guarded_loop_cse_trap(divs, 8, 12345 * g_seed);

    uint64_t cks = h1 ^ (h2 * 0x9E3779B97F4A7C15ULL);
    printf("OK 04_guarded_div_mod_no_speculate checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
