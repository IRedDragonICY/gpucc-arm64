// 14-parameter mixed GP + XMM + narrow-integer overflow-stack System V AMD64 ABI torture!
// 8 GP parameters (6 reg + 2 stack) interleaved with 10 XMM parameters (8 reg + 2 stack)!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static double mixed_18_params(
    int32_t g1, double x1, int64_t g2, float x2,
    uint8_t g3, double x3, int16_t g4, double x4,
    uint32_t g5, float x5, int64_t g6, double x6,
    int32_t g7_stk, double x7, int64_t g8_stk, double x8,
    double x9_stk, float x10_stk)
{
    int64_t gsum = (int64_t)g1 * 2 + g2 * 3 + (int64_t)g3 * 5 + (int64_t)g4 * 7
                 + (int64_t)g5 + g6 * 11 + (int64_t)g7_stk * 13 + g8_stk * 17;
    double xsum = x1 + (double)x2 * 2.0 + x3 * 3.0 + x4 * 4.0
                + (double)x5 * 5.0 + x6 * 6.0 + x7 * 7.0 + x8 * 8.0
                + x9_stk * 9.0 + (double)x10_stk * 10.0;
    return (double)gsum + xsum;
}

int main(void) {
    int s = g_seed;
    double acc = 0.0;
    for (int i = 1; i <= 10; ++i) {
        double r = mixed_18_params(
            -10 * i * s, 1.5 * i, 100LL * i, 0.5f * (float)i,
            (uint8_t)(200 + i), 2.25 * i, (int16_t)(-300 + i), 0.75 * i,
            4000u + (uint32_t)i, 1.25f, -500LL * i, 3.5,
            777 * i, 4.25, -888LL * i, 5.5,
            6.75 * i, 8.5f * (float)i);
        acc += r;
    }

    double exp = 0.0;
    for (int i = 1; i <= 10; ++i) {
        int64_t gs = (int64_t)(-10 * i) * 2 + (100LL * i) * 3 + (int64_t)(200 + i) * 5
                   + (int64_t)(-300 + i) * 7 + (int64_t)(4000 + i) + (-500LL * i) * 11
                   + (int64_t)(777 * i) * 13 + (-888LL * i) * 17;
        double xs = (1.5 * i) + (double)(0.5f * (float)i) * 2.0 + (2.25 * i) * 3.0
                  + (0.75 * i) * 4.0 + 1.25 * 5.0 + 3.5 * 6.0 + 4.25 * 7.0 + 5.5 * 8.0
                  + (6.75 * i) * 9.0 + (double)(8.5f * (float)i) * 10.0;
        exp += (double)gs + xs;
    }

    if (acc != exp) {
        printf("FAIL 11_many_args_mixed_stack_abi got=%.17g exp=%.17g\n", acc, exp);
        return 1;
    }

    uint64_t cks = (uint64_t)(int64_t)(acc * 16.0);
    printf("OK 11_many_args_mixed_stack_abi checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
