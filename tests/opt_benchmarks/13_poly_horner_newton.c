#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define VEC_N 4096
#define BASE_REPS 144

static volatile uint64_t g_seed = 0x3C6EF372FE94F82BULL;
static volatile uint64_t g_sink = 0;

static uint64_t dbl_bits(double d) {
    uint64_t u = 0;
    memcpy(&u, &d, sizeof(u));
    return u;
}

__attribute__((noinline))
static void poly_horner_newton_step(const double * restrict xs,
                                    double * restrict out,
                                    int n,
                                    double bias) {
    const double c8 =  0.00248015873015873;
    const double c7 = -0.01388888888888889;
    const double c6 =  0.04166666666666666;
    const double c5 = -0.08333333333333333;
    const double c4 =  0.16666666666666666;
    const double c3 = -0.33333333333333333;
    const double c2 =  0.50000000000000000;
    const double c1 = -0.75000000000000000;
    const double c0 =  1.25000000000000000;

    for (int i = 0; i < n; i++) {
        double x = xs[i] + bias;

        /* Degree-8 Horner evaluation */
        double p = c8;
        p = p * x + c7;
        p = p * x + c6;
        p = p * x + c5;
        p = p * x + c4;
        p = p * x + c3;
        p = p * x + c2;
        p = p * x + c1;
        p = p * x + c0;

        /* Strictly positive radicand v in [0.5, ~10.0] for 5-step Newton-Raphson sqrt */
        double v = p * p + 0.5;
        double y = 0.5 * (v + 1.0);
        y = 0.5 * (y + v / y);
        y = 0.5 * (y + v / y);
        y = 0.5 * (y + v / y);
        y = 0.5 * (y + v / y);
        y = 0.5 * (y + v / y);

        /* Strictly bounded d in [0.75, 1.75] for 4-step Newton-Raphson reciprocal (1 / d) */
        double d = 0.75 + (y / (y + 1.0));
        double r = 0.75;
        r = r * (2.0 - d * r);
        r = r * (2.0 - d * r);
        r = r * (2.0 - d * r);
        r = r * (2.0 - d * r);

        out[i] = (p + y) * r;
    }
}

__attribute__((noinline))
static uint64_t run_bench(int reps, uint64_t seed) {
    static double xs[VEC_N];
    static double out[VEC_N];

    uint64_t st = seed;
    for (int i = 0; i < VEC_N; i++) {
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        int32_t k = (int32_t)((st >> 40) & 0x3FFULL) - 512;
        xs[i] = (double)k * (1.0 / 512.0);
    }

    uint64_t acc = 0xA54FF53A5F1D36F1ULL ^ seed;
    for (int r = 0; r < reps; r++) {
        double bias = (double)((r & 31) - 16) * (1.0 / 256.0);
        poly_horner_newton_step(xs, out, VEC_N, bias);
        uint64_t sample = dbl_bits(out[(r * 131) & (VEC_N - 1)]);
        acc ^= sample + 0x9E3779B97F4A7C15ULL + (acc << 6) + (acc >> 2);
    }

    for (int i = 0; i < VEC_N; i++) {
        acc ^= dbl_bits(out[i]) + 0x9E3779B97F4A7C15ULL + (acc << 6) + (acc >> 2);
    }
    return acc;
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }
    int reps = BASE_REPS / div;
    if (reps < 1) reps = 1;

    uint64_t csum = run_bench(reps, g_seed);
    g_sink = csum;

    const uint64_t expected_full = 0x763D447823DBCF22ULL;
    const uint64_t expected_quick = 0xDE24D099D9D5B3AAULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL poly_horner_newton: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL poly_horner_newton(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH poly_horner_newton checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
