// Multi-return `static inline` functions called inside subexpressions, short-circuit conditions,
// and nested loops (tests inliner return-to-continuation-label remapping!).
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

static inline int classify_val(int x) {
    if (x < -10) return -3;
    if (x < 0)   return -1;
    if (x == 0)  return 0;
    if (x < 10)  return 1;
    if ((x & 1) == 0) return 2;
    return 5;
}

static inline int64_t clamp_and_scale(int64_t v, int64_t lo, int64_t hi) {
    if (v <= lo) return lo * 2;
    if (v >= hi) return hi * 3;
    for (int k = 0; k < 3; ++k) {
        v += k + 1;
        if (v > hi) return hi * 3 - 1;
    }
    return v;
}

__attribute__((noinline))
static int64_t run_inline_multi_return(int n, int s) {
    int64_t acc = 0;
    for (int i = -15; i < n; ++i) {
        int v = i * s;
        if (classify_val(v) != 0 && (classify_val(v + 3) > 0 || classify_val(v - 5) < 0)) {
            acc += clamp_and_scale((int64_t)v, -8, 12) + (int64_t)classify_val(v * 2);
        } else {
            acc -= 7;
        }
    }
    return acc;
}

int main(void) {
    int s = g_seed;
    int64_t got = run_inline_multi_return(20, s);
    if (got == 0) {
        printf("FAIL 06_inline_early_return_in_loop zero acc\n");
        return 1;
    }

    printf("OK 06_inline_early_return_in_loop checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
