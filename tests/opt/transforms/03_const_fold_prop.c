// OPT-PASS: const_fold_prop
// OPT-FUNC: opt_const_fold_42
// OPT-TARGET-O2-IR-NOT: IR_IMUL_RR64
// OPT-TARGET-O2-IR-NOT: IR_IMUL_RR32
// OPT-TARGET-O2-IR-NOT: IR_IMUL_RRI64
// OPT-TARGET-O2-ASM-NOT: imul
// OPT-TARGET-O2-METRIC: ir_ops_lt_o0

// White-box target 03 (target -O2):
// Multi-statement local constant propagation & constant folding (`a = 6; b = a * 7; return b;` -> 42).
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
int opt_const_fold_42(void) {
    int a = 6;
    int b = a * 7;
    int c = (b + 18) - 18;
    return c;
}

__attribute__((noinline))
long opt_const_prop_chain(long x) {
    long k1 = 12;
    long k2 = k1 * 3 + 4; // 40
    long k3 = k2 - 40;    // 0
    return x + k2 + k3;
}

int main(void) {
    int v42 = opt_const_fold_42();
    long vc = opt_const_prop_chain(100L * g_seed);
    if (v42 != 42 || vc != 140L) {
        printf("FAIL 03_const_fold_prop v42=%d vc=%ld\n", v42, vc);
        return 1;
    }
    uint64_t cks = ((uint64_t)(uint32_t)v42 << 16) ^ (uint64_t)vc;
    printf("OK 03_const_fold_prop checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
