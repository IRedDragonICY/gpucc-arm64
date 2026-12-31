// OPT-PASS: tail_call_elim
// OPT-FUNC: opt_tail_sum_acc
// OPT-TARGET-O2-IR-NOT: IR_CALL_SYM
// OPT-TARGET-O2-ASM-NOT: call

// White-box target 11 (target -O2):
// Non-escaping tail-recursive accumulator lowered to loop/jump without recursive `call` or stack growth.
#include <stdint.h>
#include <stdio.h>

static volatile long g_seed = 1;

__attribute__((noinline))
long opt_tail_sum_acc(long n, long acc) {
    if (n <= 0) {
        return acc;
    }
    return opt_tail_sum_acc(n - 1L, acc + n * 3L);
}

int main(void) {
    long n = 2000L * g_seed;
    long got = opt_tail_sum_acc(n, 10L);
    // 10 + 3 * (2000 * 2001 / 2) = 10 + 6003000 = 6003010
    if (got != 6003010L) {
        printf("FAIL 11_tail_call_elim got=%ld exp=6003010\n", got);
        return 1;
    }
    printf("OK 11_tail_call_elim checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
