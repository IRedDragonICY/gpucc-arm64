#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define N 64
#define BASE_REPS 48

static volatile uint64_t g_seed = 0xD1B54A32D192ED03ULL;
static volatile uint64_t g_sink = 0;

static uint64_t mix64(uint64_t h, uint64_t v) {
    h ^= v + 0x9E3779B97F4A7C15ULL + (h << 6) + (h >> 2);
    h ^= h >> 30;
    h *= 0xBF58476D1CE4E5B9ULL;
    h ^= h >> 27;
    h *= 0x94D049BB133111EBULL;
    h ^= h >> 31;
    return h;
}

static uint64_t dbl_bits(double d) {
    uint64_t u = 0;
    memcpy(&u, &d, sizeof(u));
    return u;
}

__attribute__((noinline))
static void gemm_fp64(const double * restrict a,
                      const double * restrict b,
                      double * restrict c) {
    for (int i = 0; i < N; i++) {
        int row_i = i * N;
        for (int j = 0; j < N; j++) {
            c[row_i + j] = 0.0;
        }
        for (int k = 0; k < N; k++) {
            double aik = a[row_i + k];
            int row_k = k * N;
            for (int j = 0; j < N; j++) {
                c[row_i + j] = c[row_i + j] + aik * b[row_k + j];
            }
        }
    }
}

__attribute__((noinline))
static uint64_t run_bench(int reps, uint64_t seed) {
    double a[N * N];
    double b[N * N];
    double c[N * N];
    uint64_t st = seed;

    for (int i = 0; i < N * N; i++) {
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        int32_t ia = (int32_t)((st >> 40) & 0xFFULL) - 128;
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        int32_t ib = (int32_t)((st >> 40) & 0xFFULL) - 128;
        a[i] = (double)ia * 0.015625;
        b[i] = (double)ib * 0.015625;
    }

    uint64_t acc = 0x243F6A8885A308D3ULL ^ seed;
    for (int r = 0; r < reps; r++) {
        gemm_fp64(a, b, c);
        int idx = (r * 97 + 13) & (N * N - 1);
        uint64_t cb = dbl_bits(c[idx]);
        acc = mix64(acc, cb);
        int32_t tweak = (int32_t)((cb >> 20) & 0x7FULL) - 64;
        a[(r * 29) & (N * N - 1)] = (double)tweak * 0.015625;
    }

    for (int i = 0; i < N * N; i++) {
        acc = mix64(acc, dbl_bits(c[i]));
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

    const uint64_t expected_full = 0x0C79FC2FDB2D84AFULL;
    const uint64_t expected_quick = 0x934FF6A357791A00ULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL gemm_fp64: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL gemm_fp64(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH gemm_fp64 checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
