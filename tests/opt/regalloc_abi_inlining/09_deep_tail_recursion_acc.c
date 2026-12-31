// Non-escaping tail-recursive accumulator functions (including swapped/permuted parameters
// and stack-passed 8-arg tail calls, which trap naive TCO argument overwrite without parallel copy!).
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint64_t tail_perm_6args(int steps, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e) {
    if (steps <= 0) {
        return a + b * 3ULL + c * 5ULL + d * 7ULL + e * 11ULL;
    }
    // Cyclic permutation of register args (b, c, d, e, a + b ^ steps)!
    // Naive sequential TCO arg assignment `a = b; ...; e = a + ...` clobbers `a` before reading it!
    return tail_perm_6args(steps - 1, b, c, d, e, (a + b) ^ (uint64_t)steps);
}

__attribute__((noinline))
static int64_t tail_8args_stack_swap(int n, int64_t a1, int64_t a2, int64_t a3,
                                     int64_t a4, int64_t a5, int64_t s1, int64_t s2) {
    // 7th and 8th parameters (s1, s2) live on the stack in System V AMD64 ABI!
    // Swapping (s2, s1 + a1) in tail recursion tests stack-slot parallel copy!
    if (n <= 0) {
        return a1 + a2 + a3 + a4 + a5 + s1 * 2 + s2 * 3;
    }
    return tail_8args_stack_swap(n - 1, a2, a3, a4, a5, s1, s2, s1 + a1 + n);
}

int main(void) {
    int s = g_seed;
    uint64_t got1 = tail_perm_6args(500 * s, 1, 2, 3, 4, 5);

    uint64_t a = 1, b = 2, c = 3, d = 4, e = 5;
    for (int st = 500; st > 0; --st) {
        uint64_t na = b, nb = c, nc = d, nd = e, ne = (a + b) ^ (uint64_t)st;
        a = na; b = nb; c = nc; d = nd; e = ne;
    }
    uint64_t exp1 = a + b * 3ULL + c * 5ULL + d * 7ULL + e * 11ULL;
    if (got1 != exp1) {
        printf("FAIL 09_deep_tail_recursion_acc got1=0x%llx exp1=0x%llx\n",
               (unsigned long long)got1, (unsigned long long)exp1);
        return 1;
    }

    int64_t got2 = tail_8args_stack_swap(60 * s, 1, 2, 3, 4, 5, 10, 20);
    int64_t x1 = 1, x2 = 2, x3 = 3, x4 = 4, x5 = 5, y1 = 10, y2 = 20;
    for (int n = 60; n > 0; --n) {
        int64_t nx1 = x2, nx2 = x3, nx3 = x4, nx4 = x5, nx5 = y1, ny1 = y2, ny2 = y1 + x1 + n;
        x1 = nx1; x2 = nx2; x3 = nx3; x4 = nx4; x5 = nx5; y1 = ny1; y2 = ny2;
    }
    int64_t exp2 = x1 + x2 + x3 + x4 + x5 + y1 * 2 + y2 * 3;
    if (got2 != exp2) {
        printf("FAIL 09_deep_tail_recursion_acc got2=%lld exp2=%lld\n",
               (long long)got2, (long long)exp2);
        return 2;
    }

    uint64_t cks = got1 ^ (uint64_t)got2;
    printf("OK 09_deep_tail_recursion_acc checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
