// Deeply interleaved GP (integer) + XMM (float/double) expression trees inside loops.
// Stresses simultaneous GP + XMM register allocation, int<->fp conversions, and stack temp slots.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static double mixed_tree_step(int64_t a, int64_t b, int32_t c, double x, double y, float z) {
    double left = ((double)(a * 3 - b * 2) + (x * 1.5 - y * 0.25)) * ((double)(c ^ 0x1F) + 1.0);
    double right = ((double)((a ^ b) + (int64_t)c) / ((double)z + 4.0)) + (x + y) * 0.5;
    int64_t back_i = (int64_t)(left * 0.125) - (int64_t)(right * 0.25);
    return (left - right) + (double)(back_i * 3 + (a & 7));
}

int main(void) {
    int s = g_seed;
    uint64_t cks = 0;
    double total = 0.0;

    for (int i = 1; i <= 24; ++i) {
        int64_t a = (int64_t)(i * 11 - 30) * s;
        int64_t b = (int64_t)(i * 5 + 7) * s;
        int32_t c = (i * 13) ^ 9;
        double  x = (double)i * 2.25;
        double  y = (double)(25 - i) * 0.75;
        float   z = (float)(i & 7) * 0.5f;

        double r = mixed_tree_step(a, b, c, x, y, z);
        total += r;
        int64_t scaled = (int64_t)(r * 64.0);
        cks = cks * 131ULL ^ (uint64_t)scaled;
    }

    if (total == 0.0 || __builtin_isnan(total)) {
        printf("FAIL 08_mixed_gp_xmm_expr_trees total=%g\n", total);
        return 1;
    }

    printf("OK 08_mixed_gp_xmm_expr_trees checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
