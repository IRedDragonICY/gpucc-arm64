// OPT-PASS: cmp_branch_fusion
// OPT-FUNC: opt_cmp_branch_clamp
// OPT-BASELINE-O1-IR-NOT: IR_SETCC
// OPT-BASELINE-O1-IR: IR_CMP_RR64
// OPT-BASELINE-O1-IR: IR_JCC
// OPT-BASELINE-O1-ASM-NOT: setl
// OPT-BASELINE-O1-ASM-NOT: setg

// White-box target 13 (baseline -O1):
// Step 1D Compare + SetCC + Test + JCC 4-op -> 2-op branch fusion eliminates `IR_SETCC` on relational `if`.
#include <stdint.h>
#include <stdio.h>

static volatile long g_seed = 1;

__attribute__((noinline))
long opt_cmp_branch_clamp(long x, long lo, long hi) {
    if (x < lo) {
        return lo;
    }
    if (x > hi) {
        return hi;
    }
    return x;
}

int main(void) {
    long s = g_seed;
    if (opt_cmp_branch_clamp(-50L * s, -10L, 20L) != -10L) return 1;
    if (opt_cmp_branch_clamp(7L * s, -10L, 20L) != 7L) return 2;
    if (opt_cmp_branch_clamp(99L * s, -10L, 20L) != 20L) return 3;

    uint64_t cks = 0;
    for (long v = -25; v <= 30; ++v) {
        long r = opt_cmp_branch_clamp(v * s, -10L, 20L);
        cks = cks * 131ULL + (uint64_t)r;
    }
    printf("OK 13_cmp_branch_fusion checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
