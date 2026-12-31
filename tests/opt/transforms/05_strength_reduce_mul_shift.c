// OPT-PASS: strength_reduce_mul_shift
// OPT-FUNC: opt_strength_reduce_u64
// OPT-TARGET-O2-IR-NOT: IR_IMUL_RR64
// OPT-TARGET-O2-IR-NOT: IR_IMUL_RRI64
// OPT-TARGET-O2-IR-NOT: IR_DIV64
// OPT-TARGET-O2-ASM-NOT: imul
// OPT-TARGET-O2-ASM-NOT: div
// OPT-TARGET-O2-METRIC: ir_ops_lt_o0

// White-box target 05 (target -O2):
// Strength reduction of `* 8`, `* 5` -> `shl`/`lea`, and unsigned `/ 16`, `% 32` -> `shr`/`and`.
#include <stdint.h>
#include <stdio.h>

static volatile uint64_t g_seed = 1ULL;

__attribute__((noinline))
uint64_t opt_strength_reduce_u64(uint64_t x, uint64_t y) {
    uint64_t m8 = x * 8ULL;
    uint64_t m5 = y * 5ULL;
    uint64_t d16 = x / 16ULL;
    uint64_t r32 = y % 32ULL;
    return m8 + m5 + d16 + r32;
}

int main(void) {
    uint64_t s = g_seed;
    uint64_t cks = 0;
    for (uint64_t i = 0; i < 64; ++i) {
        uint64_t x = (i * 37ULL + 19ULL) * s;
        uint64_t y = (i * 53ULL + 7ULL) * s;
        uint64_t got = opt_strength_reduce_u64(x, y);
        uint64_t exp = (x << 3) + (y * 4ULL + y) + (x >> 4) + (y & 31ULL);
        if (got != exp) {
            printf("FAIL 05_strength_reduce_mul_shift i=%llu\n", (unsigned long long)i);
            return 1;
        }
        cks = cks * 131ULL + got;
    }
    printf("OK 05_strength_reduce_mul_shift checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
