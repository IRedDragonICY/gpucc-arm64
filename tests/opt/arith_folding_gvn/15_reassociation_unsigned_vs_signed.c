// Expression reassociation trap:
// Signed `(a - c) + b` when `a = INT32_MAX - 2, b = 10, c = 20` is 100% UB-free (`(INT32_MAX-22)+10`),
// whereas illegally reassociating signed `(a - c) + b` into `(a + b) - c` overflows `a + b`!
// Also tests unsigned modular reassociationchains `(u + c1) - (u - c2)`.
#include <limits.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int32_t signed_safe_order(int32_t a, int32_t b, int32_t c) {
    // Evaluation order in C: (a - c) is computed first (no overflow), then + b (no overflow).
    return (a - c) + b;
}

__attribute__((noinline))
static int64_t signed64_safe_chain(int64_t a, int64_t b, int64_t c, int64_t d) {
    return ((a - c) + b) - d;
}

__attribute__((noinline))
static uint32_t unsigned_modular_cancel(uint32_t u, uint32_t v) {
    uint32_t t1 = (u + 0x9E3779B9u) + (v + 0x7F4A7C15u);
    uint32_t t2 = t1 - u - v;
    return t2;
}

int main(void) {
    int s = g_seed;
    int32_t r1 = signed_safe_order(INT32_MAX - 2, 10 * s, 20 * s);
    if (r1 != INT32_MAX - 12) {
        printf("FAIL 15_reassociation_unsigned_vs_signed r1=%d\n", r1);
        return 1;
    }

    int32_t r2 = signed_safe_order(INT32_MIN + 5, -20 * s, -30 * s);
    // (INT32_MIN + 5 - (-30)) + (-20) = INT32_MIN + 15
    if (r2 != INT32_MIN + 15) {
        printf("FAIL 15_reassociation_unsigned_vs_signed r2=%d\n", r2);
        return 2;
    }

    int64_t r3 = signed64_safe_chain(INT64_MAX - 10LL, 50LL * s, 100LL * s, -25LL * s);
    if (r3 != INT64_MAX - 35LL) {
        printf("FAIL 15_reassociation_unsigned_vs_signed r3=%lld\n", (long long)r3);
        return 3;
    }

    uint64_t cks = (uint64_t)(uint32_t)r1 ^ (uint64_t)(uint32_t)r2 ^ (uint64_t)r3;
    for (uint32_t i = 0; i < 32; ++i) {
        uint32_t c = unsigned_modular_cancel(i * 0x10203041u, i * 0x80000003u + 7u);
        if (c != (uint32_t)(0x9E3779B9u + 0x7F4A7C15u)) {
            printf("FAIL 15_reassociation_unsigned_vs_signed cancel=0x%08x\n", c);
            return 4;
        }
        cks = cks * 131ULL + (uint64_t)c;
    }

    printf("OK 15_reassociation_unsigned_vs_signed checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
