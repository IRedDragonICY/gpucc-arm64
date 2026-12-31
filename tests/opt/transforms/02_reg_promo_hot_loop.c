// OPT-PASS: reg_promo_hot_loop
// OPT-FUNC: opt_hot_loop_sum
// OPT-BASELINE-O1-IR-NOT: callee_mask=0x0
// OPT-BASELINE-O1-IR-NOT: IR_MOV_RM64
// OPT-BASELINE-O1-IR-NOT: IR_MOV_MR64
// OPT-BASELINE-O1-ASM: %rbx

// White-box target 02 (baseline -O1):
// Hot-loop scalar locals promoted from [rbp - disp] stack slots into callee-saved registers (RBX, R12..R15).
#include <stdint.h>
#include <stdio.h>

static volatile long g_seed = 1;

__attribute__((noinline))
long opt_hot_loop_sum(long n, long step) {
    long sum = 0;
    long i = 0;
    while (i < n) {
        sum = sum + (i ^ step);
        i = i + 1;
    }
    return sum;
}

int main(void) {
    long n = 100 * g_seed;
    long step = 13 * g_seed;
    long got = opt_hot_loop_sum(n, step);

    long exp = 0;
    for (long i = 0; i < 100; ++i) exp += (i ^ 13);
    if (got != exp) {
        printf("FAIL 02_reg_promo_hot_loop got=%ld exp=%ld\n", got, exp);
        return 1;
    }
    printf("OK 02_reg_promo_hot_loop checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
