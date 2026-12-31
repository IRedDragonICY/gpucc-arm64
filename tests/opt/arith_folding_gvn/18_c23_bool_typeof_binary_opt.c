// FLAGS: -std=c23
// C23 `bool`, `typeof`, binary literals, and typed expressions under algebraic & GVN optimization.
#include <stdint.h>
#include <stdio.h>

#if !defined(__STDC_VERSION__) || __STDC_VERSION__ < 202000L
#include <stdbool.h>
#define C23_TYPEOF __typeof__
#else
#define C23_TYPEOF typeof
#endif

static volatile int g_seed = 1;

__attribute__((noinline))
static uint64_t c23_opt_kernel(uint32_t x, int32_t y) {
    uint32_t mask = 0b1010010111000011u;
    C23_TYPEOF(x) m1 = (x ^ mask) + (uint32_t)0b1111u;
    C23_TYPEOF(y) s1 = (y > -1000 && y < 1000) ? (y * 3 - 7) : y;
    bool flag_hi = (m1 & 0b100000000000u);
    bool flag_neg = (s1 < 0);
    return (uint64_t)m1 + ((uint64_t)(uint32_t)s1 << 16)
         + (uint64_t)((int)flag_hi * 17 + (int)flag_neg * 31);
}

int main(void) {
    int s = g_seed;
    uint64_t cks = 0;
    for (int i = -15; i <= 15; ++i) {
        uint32_t x = (uint32_t)(i + 20) * 0x123u * (uint32_t)s;
        int32_t y = i * 23 * s;
        uint64_t r = c23_opt_kernel(x, y);
        cks = cks * 131ULL ^ r;
    }
    if (cks == 0) {
        printf("FAIL 18_c23_bool_typeof_binary_opt zero cks\n");
        return 1;
    }
    printf("OK 18_c23_bool_typeof_binary_opt checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
