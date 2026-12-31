// OPT-PASS: peephole_push_pop_imm
// OPT-FUNC: opt_peephole_alu
// OPT-BASELINE-O1-IR-NOT: IR_POP
// OPT-BASELINE-O1-IR-NOT: IR_PUSH r1=0
// OPT-BASELINE-O1-IR: IR_ADD_RI64
// OPT-BASELINE-O1-ASM-NOT: pop

// White-box target 01 (baseline -O1):
// Direct local assignment fusion + binary push/pop elimination + immediate-RHS ALU fusion + `+ 0` elimination.
#include <stdint.h>
#include <stdio.h>

static volatile long g_seed = 1;

__attribute__((noinline))
long opt_peephole_alu(long x) {
    long a = x + 0;
    long b = a + 17;
    long c = b - 5;
    long d = c ^ 0x3F;
    return d;
}

int main(void) {
    long s = g_seed;
    uint64_t cks = 0;
    for (long i = -10; i <= 25; ++i) {
        long in = i * s;
        long got = opt_peephole_alu(in);
        long exp = ((in + 12) ^ 0x3F);
        if (got != exp) {
            printf("FAIL 01_peephole_push_pop_imm in=%ld got=%ld exp=%ld\n", in, got, exp);
            return 1;
        }
        cks = cks * 131ULL + (uint64_t)got;
    }
    printf("OK 01_peephole_push_pop_imm checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
