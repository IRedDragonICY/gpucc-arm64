// File-scope global variable vs pointer parameter aliasing (`fn(&g_counter)` vs `fn(&local)`).
// Catches unsound promotion of globals into registers across pointer stores inside loops.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;
static int64_t g_counter = 0;
static int64_t g_aux = 0;

__attribute__((noinline))
static int64_t global_param_loop(int64_t *p, int64_t *q, int n) {
    int64_t acc = 0;
    for (int i = 0; i < n; ++i) {
        g_counter += 3;
        *p += (int64_t)(i + 1);
        acc += g_counter * 2;
        g_aux -= 1;
        *q ^= (int64_t)(i * 5 + 7);
        acc += g_aux + *p;
    }
    return acc;
}

int main(void) {
    int s = g_seed;

    // Case 1: p aliases g_counter, q aliases g_aux!
    g_counter = 10 * s;
    g_aux = 100 * s;
    int64_t got1 = global_param_loop(&g_counter, &g_aux, 12);

    int64_t rc = 10 * s, ra = 100 * s, exp1 = 0;
    for (int i = 0; i < 12; ++i) {
        rc += 3;
        rc += (int64_t)(i + 1);
        exp1 += rc * 2;
        ra -= 1;
        ra ^= (int64_t)(i * 5 + 7);
        exp1 += ra + rc;
    }
    if (got1 != exp1 || g_counter != rc || g_aux != ra) {
        printf("FAIL 15_global_vs_param_aliasing aliased got=%lld exp=%lld\n",
               (long long)got1, (long long)exp1);
        return 1;
    }

    // Case 2: p and q point to disjoint locals
    g_counter = 10 * s;
    g_aux = 100 * s;
    int64_t loc_p = 5, loc_q = 9;
    int64_t got2 = global_param_loop(&loc_p, &loc_q, 12);
    if (got2 == got1) {
        printf("FAIL 15_global_vs_param_aliasing unexpected collision\n");
        return 2;
    }

    uint64_t cks = (uint64_t)got1 ^ ((uint64_t)got2 * 0x9E3779B97F4A7C15ULL);
    printf("OK 15_global_vs_param_aliasing checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
