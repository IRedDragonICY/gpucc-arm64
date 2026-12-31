// OPT-PASS: licm_loop_invariant
// OPT-FUNC: opt_licm_hoist
// OPT-TARGET-O2-ASM: imul
// OPT-TARGET-O2-METRIC: ir_ops_lt_o0

// White-box target 09 (target -O2):
// Loop-Invariant Code Motion hoists invariant struct field loads & multiplications out of inner hot loop.
#include <stdint.h>
#include <stdio.h>

static volatile long g_seed = 1;

struct LicmParams {
    long scale_a;
    long scale_b;
    long bias;
};

__attribute__((noinline))
long opt_licm_hoist(long * restrict out,
                    const long * restrict in,
                    const struct LicmParams * restrict cfg,
                    long n) {
    long total = 0;
    for (long i = 0; i < n; ++i) {
        long inv = cfg->scale_a * cfg->scale_b + cfg->bias * 13L;
        long val = in[i] + inv;
        out[i] = val;
        total += val;
    }
    return total;
}

int main(void) {
    long s = g_seed;
    struct LicmParams cfg = {7L * s, 11L * s, 3L * s}; // inv = 77 + 39 = 116
    long in[32], out[32];
    for (int i = 0; i < 32; ++i) {
        in[i] = (long)(i * 5);
        out[i] = 0;
    }

    long got = opt_licm_hoist(out, in, &cfg, 32);
    long exp = 0;
    for (int i = 0; i < 32; ++i) {
        long ev = (long)(i * 5) + 116L;
        if (out[i] != ev) {
            printf("FAIL 09_licm_loop_invariant i=%d got=%ld exp=%ld\n", i, out[i], ev);
            return 1;
        }
        exp += ev;
    }
    if (got != exp) {
        printf("FAIL 09_licm_loop_invariant sum got=%ld exp=%ld\n", got, exp);
        return 2;
    }
    printf("OK 09_licm_loop_invariant checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
