// OPT-PASS: dead_code_branch_elim
// OPT-FUNC: opt_dce_dead_branch
// OPT-TARGET-O2-IR-NOT: IR_CALL_SYM
// OPT-TARGET-O2-IR-NOT: IR_JCC
// OPT-TARGET-O2-ASM-NOT: call
// OPT-TARGET-O2-METRIC: ir_ops_lt_o0

// White-box target 04 (target -O2):
// Post-constant-propagation unreachable branch elimination & dead pure computation DCE.
#include <stdint.h>
#include <stdio.h>

static volatile long g_seed = 1;

__attribute__((noinline))
static long never_called_heavy(long v) {
    return v * 99991L + 777L;
}

__attribute__((noinline))
long opt_dce_dead_branch(long x) {
    int always_false = 0;
    long dead_calc = (x * 37L) ^ 0x12345L;
    (void)dead_calc;
    if (always_false) {
        return never_called_heavy(x);
    }
    return x + 15L;
}

int main(void) {
    long in = 27L * g_seed;
    long got = opt_dce_dead_branch(in);
    if (got != 42L) {
        printf("FAIL 04_dead_code_branch_elim got=%ld exp=42\n", got);
        return 1;
    }
    // Keep never_called_heavy referenced from main when g_seed == 0 so GCC doesn't warn unused
    if (g_seed == 0) {
        got += never_called_heavy(1);
    }
    printf("OK 04_dead_code_branch_elim checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
