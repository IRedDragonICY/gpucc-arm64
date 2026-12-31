#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define N 64
#define TILE 16
#define BASE_REPS 48

static volatile uint64_t g_seed = 0x9E3779B97F4A7C15ULL;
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

__attribute__((noinline))
static void gemm_tile_i32(const int32_t * restrict a,
                          const int32_t * restrict b,
                          int32_t * restrict c) {
    for (int i = 0; i < N * N; i++) {
        c[i] = 0;
    }
    for (int ii = 0; ii < N; ii += TILE) {
        for (int kk = 0; kk < N; kk += TILE) {
            for (int jj = 0; jj < N; jj += TILE) {
                for (int i = ii; i < ii + TILE; i++) {
                    int row_i = i * N;
                    for (int k = kk; k < kk + TILE; k++) {
                        int32_t aik = a[row_i + k];
                        int row_k = k * N;
                        for (int j = jj; j < jj + TILE; j++) {
                            c[row_i + j] += aik * b[row_k + j];
                        }
                    }
                }
            }
        }
    }
}

__attribute__((noinline))
static uint64_t run_bench(int reps, uint64_t seed) {
    int32_t a[N * N];
    int32_t b[N * N];
    int32_t c[N * N];
    uint64_t st = seed;

    for (int i = 0; i < N * N; i++) {
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        a[i] = (int32_t)((int64_t)((st >> 32) & 0x1FFULL) - 256);
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        b[i] = (int32_t)((int64_t)((st >> 32) & 0x1FFULL) - 256);
    }

    uint64_t acc = 0x123456789ABCDEF0ULL ^ seed;
    for (int r = 0; r < reps; r++) {
        gemm_tile_i32(a, b, c);
        int idx = (r * 73) & (N * N - 1);
        int32_t sample = c[idx];
        acc = mix64(acc, (uint64_t)(uint32_t)sample ^ (uint64_t)(uint32_t)c[(idx + 1013) & (N * N - 1)]);
        a[(r * 17) & (N * N - 1)] = (int32_t)(((sample & 0x1FF) - 256));
        b[(r * 31 + 5) & (N * N - 1)] = (int32_t)((((sample >> 8) & 0x1FF) - 256));
    }

    for (int i = 0; i < N * N; i += 4) {
        uint64_t pack = ((uint64_t)(uint32_t)c[i] << 32) | (uint64_t)(uint32_t)c[i + 1];
        uint64_t pack2 = ((uint64_t)(uint32_t)c[i + 2] << 32) | (uint64_t)(uint32_t)c[i + 3];
        acc = mix64(acc, pack ^ (pack2 * 0x9E3779B185EBCA87ULL));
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

    const uint64_t expected_full = 0x8AEF5C7EE035D20AULL;
    const uint64_t expected_quick = 0xA2D7670BA43368BFULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL gemm_tile_i32: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL gemm_tile_i32(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH gemm_tile_i32 checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
