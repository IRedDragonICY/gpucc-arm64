// Extreme XMM Spiller Torture:
// 20 simultaneously live `double`/`float` values live across `fmod` and 8-XMM-arg helper calls!
// In System V AMD64 ABI, ALL XMM0..XMM15 registers are caller-saved across function calls!
#include <math.h>
#include <stdint.h>
#include <stdio.h>

static volatile double g_seed = 1.0;

__attribute__((noinline))
static double clobber_all_xmm_8args(double a0, double a1, double a2, double a3,
                                    double a4, double a5, double a6, double a7) {
    // Also uses local temporaries to dirty upper XMM registers!
    double t0 = a0 * 0.5 + a1 * 0.25;
    double t1 = a2 * 0.5 + a3 * 0.25;
    double t2 = a4 * 0.5 + a5 * 0.25;
    double t3 = a6 * 0.5 + a7 * 0.25;
    return (t0 + t1 + t2 + t3) * 0.125;
}

__attribute__((noinline))
static double run_20_live_xmm(double b, int trips) {
    // Use dyadic rationals (powers of 2) where possible + fmod for exact deterministic checks!
    double x01 = b + 1.0,  x02 = b + 2.0,  x03 = b + 3.0,  x04 = b + 4.0,  x05 = b + 5.0;
    double x06 = b + 6.0,  x07 = b + 7.0,  x08 = b + 8.0,  x09 = b + 9.0,  x10 = b + 10.0;
    double x11 = b + 11.0, x12 = b + 12.0, x13 = b + 13.0, x14 = b + 14.0, x15 = b + 15.0;
    double x16 = b + 16.0;
    float  f17 = (float)b + 17.0f, f18 = (float)b + 18.0f;
    float  f19 = (float)b + 19.0f, f20 = (float)b + 20.0f;

    for (int i = 0; i < trips; ++i) {
        double m1 = fmod(x05 + x12, 16.0);
        double m2 = clobber_all_xmm_8args(x01, x03, x07, x09, x11, x13, x15, x16);

        x01 = x01 * 0.5 + m1;
        x02 = x02 * 0.5 + x01;
        x03 = x03 * 0.5 + m2;
        x04 = x04 * 0.5 + x02;
        x05 = x05 * 0.5 + x03;
        x06 = x06 * 0.5 + x04;
        x07 = x07 * 0.5 + x05;
        x08 = x08 * 0.5 + x06;
        x09 = x09 * 0.5 + x07;
        x10 = x10 * 0.5 + x08;
        x11 = x11 * 0.5 + x09;
        x12 = x12 * 0.5 + x10;
        x13 = x13 * 0.5 + x11;
        x14 = x14 * 0.5 + x12;
        x15 = x15 * 0.5 + x13;
        x16 = x16 * 0.5 + x14 + (double)f20 * 0.25;

        f17 = f17 * 0.5f + 1.0f;
        f18 = f18 * 0.5f + f17 * 0.25f;
        f19 = f19 * 0.5f + f18 * 0.25f;
        f20 = f20 * 0.5f + f19 * 0.25f;
    }

    return (x01 + x02 + x03 + x04 + x05 + x06 + x07 + x08 +
            x09 + x10 + x11 + x12 + x13 + x14 + x15 + x16) +
           (double)(f17 + f18 + f19 + f20);
}

static double ref_20_xmm_array(double b, int trips) {
    double x[17];
    float f[5];
    for (int k = 1; k <= 16; ++k) x[k] = b + (double)k;
    for (int k = 1; k <= 4; ++k) f[k] = (float)b + (float)(16 + k);
    for (int i = 0; i < trips; ++i) {
        double m1 = fmod(x[5] + x[12], 16.0);
        double m2 = clobber_all_xmm_8args(x[1], x[3], x[7], x[9], x[11], x[13], x[15], x[16]);
        x[1] = x[1] * 0.5 + m1;
        x[2] = x[2] * 0.5 + x[1];
        x[3] = x[3] * 0.5 + m2;
        for (int k = 4; k <= 15; ++k) x[k] = x[k] * 0.5 + x[k - 2];
        x[16] = x[16] * 0.5 + x[14] + (double)f[4] * 0.25;
        f[1] = f[1] * 0.5f + 1.0f;
        f[2] = f[2] * 0.5f + f[1] * 0.25f;
        f[3] = f[3] * 0.5f + f[2] * 0.25f;
        f[4] = f[4] * 0.5f + f[3] * 0.25f;
    }
    double sum = 0.0;
    for (int k = 1; k <= 16; ++k) sum += x[k];
    sum += (double)(f[1] + f[2] + f[3] + f[4]);
    return sum;
}

int main(void) {
    double base = 4.0 * g_seed;
    double got = run_20_live_xmm(base, 8);
    double exp = ref_20_xmm_array(base, 8);
    double diff = fabs(got - exp);
    if (diff > 1e-9) {
        printf("FAIL 02_extreme_xmm_spiller_20_live got=%.17g exp=%.17g\n", got, exp);
        return 1;
    }

    uint64_t cks = (uint64_t)(got * 1048576.0);
    printf("OK 02_extreme_xmm_spiller_20_live checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
