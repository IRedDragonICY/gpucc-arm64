// OPT-PASS: div_const_magic_mul
// OPT-FUNC: opt_div_by_10_and_7
// OPT-TARGET-O2-IR-NOT: IR_IDIV64
// OPT-TARGET-O2-IR-NOT: IR_IDIV32
// OPT-TARGET-O2-IR-NOT: IR_DIV64
// OPT-TARGET-O2-IR-NOT: IR_DIV32
// OPT-TARGET-O2-ASM-NOT: idiv
// OPT-TARGET-O2-ASM-NOT: divq
// OPT-TARGET-O2-ASM-NOT: divl

// White-box target 06 (target -O2):
// Division by non-power-of-2 constants (10 and 7) lowered via magic-multiplier `imul` + shift, zero `idiv`/`div`.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
int64_t opt_div_by_10_and_7(int64_t a, uint64_t b) {
    int64_t q10 = a / 10LL;
    uint64_t q7 = b / 7ULL;
    return q10 + (int64_t)q7;
}

__attribute__((noinline))
static int64_t hw_oracle(int64_t a, int64_t d1, uint64_t b, uint64_t d2) {
    return (a / d1) + (int64_t)(b / d2);
}

int main(void) {
    int s = g_seed;
    static const int64_t a_cases[] = {0, 1, -1, 9, -9, 10, -10, 11, -11, 123456789LL, -123456789LL};
    static const uint64_t b_cases[] = {0ULL, 1ULL, 6ULL, 7ULL, 8ULL, 700000007ULL, 0x123456789ABCULL};

    uint64_t cks = 0;
    for (size_t i = 0; i < sizeof(a_cases) / sizeof(a_cases[0]); ++i) {
        for (size_t j = 0; j < sizeof(b_cases) / sizeof(b_cases[0]); ++j) {
            int64_t a = a_cases[i] * s;
            uint64_t b = b_cases[j] * (uint64_t)s;
            int64_t got = opt_div_by_10_and_7(a, b);
            int64_t exp = hw_oracle(a, 10, b, 7);
            if (got != exp) {
                printf("FAIL 06_div_const_magic_mul a=%lld b=%llu got=%lld exp=%lld\n",
                       (long long)a, (unsigned long long)b, (long long)got, (long long)exp);
                return 1;
            }
            cks = cks * 131ULL ^ (uint64_t)got;
        }
    }
    printf("OK 06_div_const_magic_mul checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
