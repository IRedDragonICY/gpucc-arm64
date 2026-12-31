// OPT-PASS: cse_gvn_redundant_expr
// OPT-FUNC: opt_cse_reuse_expr
// OPT-TARGET-O2-ASM: imul
// OPT-TARGET-O2-METRIC: ir_ops_lt_o0

// White-box target 07 (target -O2):
// Common Subexpression Elimination / Global Value Numbering reuses `(a * b + c)` without recomputing `a * b`.
#include <stdint.h>
#include <stdio.h>

static volatile long g_seed = 1;

__attribute__((noinline))
long opt_cse_reuse_expr(long a, long b, long c) {
    long t1 = (a * b + c);
    long t2 = (a * b + c);
    long t3 = (a * b + c);
    return t1 + (t2 << 1) + (t3 << 2);
}

int main(void) {
    long s = g_seed;
    uint64_t cks = 0;
    for (long i = 1; i <= 20; ++i) {
        long a = i * 3 * s;
        long b = (i + 5) * s;
        long c = (i * 7 - 11) * s;
        long got = opt_cse_reuse_expr(a, b, c);
        long exp = (a * b + c) * 7L;
        if (got != exp) {
            printf("FAIL 07_cse_gvn_redundant_expr i=%ld got=%ld exp=%ld\n", i, got, exp);
            return 1;
        }
        cks = cks * 131ULL + (uint64_t)got;
    }
    printf("OK 07_cse_gvn_redundant_expr checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
