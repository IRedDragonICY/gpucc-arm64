// OPT-PASS: inline_small_static
// OPT-FUNC: opt_inline_caller
// OPT-TARGET-O2-IR-NOT: IR_CALL_SYM
// OPT-TARGET-O2-ASM-NOT: call
// OPT-TARGET-O2-METRIC: ir_ops_lt_o0

// White-box target 10 (target -O2):
// Small `static inline` helper functions inlined directly into caller, eliminating `call` instructions.
#include <stdint.h>
#include <stdio.h>

static volatile long g_seed = 1;

static inline long sq_plus_three(long v) {
    return v * v + 3L;
}

static inline long affine_combine(long a, long b) {
    return (a << 2) - b + 9L;
}

__attribute__((noinline))
long opt_inline_caller(long x, long y) {
    long p = sq_plus_three(x);
    long q = sq_plus_three(y);
    return affine_combine(p, q);
}

int main(void) {
    long s = g_seed;
    uint64_t cks = 0;
    for (long i = -8; i <= 12; ++i) {
        long x = i * s;
        long y = (i + 3) * s;
        long got = opt_inline_caller(x, y);
        long p = x * x + 3L;
        long q = y * y + 3L;
        long exp = (p << 2) - q + 9L;
        if (got != exp) {
            printf("FAIL 10_inline_small_static i=%ld got=%ld exp=%ld\n", i, got, exp);
            return 1;
        }
        cks = cks * 131ULL + (uint64_t)got;
    }
    printf("OK 10_inline_small_static checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
