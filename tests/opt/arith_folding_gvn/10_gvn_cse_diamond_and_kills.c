// GVN / CSE value-numbering across diamond CFGs:
// 1. Valid CSE across join point when operands dominate and are unmutated.
// 2. Kill trap: one arm mutates `a` (or `*p` aliasing `*a_ptr`), invalidating `(a * b + c)` at join!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t gvn_diamond_pure(int cond, int64_t a, int64_t b, int64_t c) {
    int64_t arm;
    if (cond) {
        arm = (a * b + c) * 2;
    } else {
        arm = (b * a + c) + 9; // commutative match with a * b + c
    }
    int64_t post = (a * b + c);
    return arm + post;
}

__attribute__((noinline))
static int64_t gvn_diamond_scalar_kill(int cond, int64_t a, int64_t b, int64_t c) {
    int64_t pre = a * b + c;
    if (cond) {
        a += 1; // KILLS `a * b + c` on true arm ONLY!
    }
    int64_t post = a * b + c; // MUST NOT reuse `pre` when cond != 0!
    return pre * 10 + post;
}

__attribute__((noinline))
static int64_t gvn_diamond_memory_kill(int cond, const int64_t *ap, int64_t *maybe_alias, int64_t b) {
    int64_t pre = (*ap) * b + 7;
    if (cond) {
        *maybe_alias += 5; // KILLS *ap when maybe_alias == ap!
    }
    int64_t post = (*ap) * b + 7;
    return pre + post * 3;
}

int main(void) {
    int s = g_seed;
    int64_t a = 6 * s, b = 7 * s, c = 5 * s; // a*b+c = 47

    if (gvn_diamond_pure(1, a, b, c) != 47 * 2 + 47) return 1;
    if (gvn_diamond_pure(0, a, b, c) != (47 + 9) + 47) return 2;

    // Scalar kill: when cond=1, pre=47, a becomes 7 -> post = 7*7+5 = 54 -> 470 + 54 = 524
    if (gvn_diamond_scalar_kill(1 * s, a, b, c) != 524) {
        printf("FAIL 10_gvn_cse_diamond_and_kills scalar kill=%lld\n",
               (long long)gvn_diamond_scalar_kill(1 * s, a, b, c));
        return 3;
    }
    // When cond=0, pre=47, post=47 -> 517
    if (gvn_diamond_scalar_kill(0, a, b, c) != 517) return 4;

    // Memory kill with aliasing pointers
    int64_t cell = 4 * s;
    int64_t mk1 = gvn_diamond_memory_kill(1 * s, &cell, &cell, 10);
    // pre = 4*10+7 = 47; cell becomes 9; post = 9*10+7 = 97 -> 47 + 291 = 338
    if (mk1 != 338 || cell != 9) {
        printf("FAIL 10_gvn_cse_diamond_and_kills mem kill=%lld cell=%lld\n",
               (long long)mk1, (long long)cell);
        return 5;
    }

    uint64_t cks = (uint64_t)mk1 ^ ((uint64_t)gvn_diamond_scalar_kill(1, 11, 13, 17) << 16);
    printf("OK 10_gvn_cse_diamond_and_kills checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
