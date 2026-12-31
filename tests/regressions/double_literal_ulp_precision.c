/*
 * Regression: Decimal floating-point literal 1-ULP precision loss in frontend parser
 * Discovered by: scripts/fuzz_abi.py (all 31 non-timeout static cases + 98/100 fuzz seeds)
 *
 * Symptom:
 *   Exact binary64 literals formatted with trailing decimal zeros (e.g. -959.00000000,
 *   -915.71875000) are parsed by gpucc 1 ULP below the IEEE-754 value (likely from
 *   repeated `* 0.1` scaling instead of exact strtod / power-of-10 division):
 *     gcc/clang: -959.00000000 -> 0xc08df80000000000
 *     gpucc:     -959.00000000 -> 0xc08df7ffffffffff
 *
 * Expected (gcc / clang): a=c08c9dc000000000 b=c08df80000000000 eq=1
 * Actual   (gpucc):       a=c08c9dbfffffffff b=c08df7ffffffffff eq=0
 */
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static uint64_t dbl_bits(double x) {
    uint64_t u = 0;
    memcpy(&u, &x, sizeof(u));
    return u;
}

int main(void) {
    volatile double a = -915.71875000;
    volatile double b = -959.00000000;
    volatile double b_exact = -959.0;
    printf("a=%016llx b=%016llx eq=%d\n",
           (unsigned long long)dbl_bits(a),
           (unsigned long long)dbl_bits(b),
           (int)(b == b_exact));
    return 0;
}
