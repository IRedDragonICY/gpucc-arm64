#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define GRID 128
#define BASE_STEPS 224

static volatile uint64_t g_seed = 0x517CC1B727220A95ULL;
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
static void jacobi_step_2d(const double * restrict src,
                           double * restrict dst,
                           const int32_t * restrict isrc,
                           int32_t * restrict idst) {
    for (int r = 1; r < GRID - 1; r++) {
        int row = r * GRID;
        int up = (r - 1) * GRID;
        int dn = (r + 1) * GRID;
        for (int c = 1; c < GRID - 1; c++) {
            double north = src[up + c];
            double south = src[dn + c];
            double west  = src[row + (c - 1)];
            double east  = src[row + (c + 1)];
            double cent  = src[row + c];
            dst[row + c] = ((north + south) + (west + east) + 4.0 * cent) * 0.125;

            int32_t in = isrc[up + c];
            int32_t is = isrc[dn + c];
            int32_t iw = isrc[row + (c - 1)];
            int32_t ie = isrc[row + (c + 1)];
            int32_t ic = isrc[row + c];
            idst[row + c] = (in + is + iw + ie + ic * 4) / 8;
        }
    }
}

__attribute__((noinline))
static uint64_t run_bench(int steps, uint64_t seed) {
    static double g0[GRID * GRID];
    static double g1[GRID * GRID];
    static int32_t i0[GRID * GRID];
    static int32_t i1[GRID * GRID];

    uint64_t st = seed;
    for (int idx = 0; idx < GRID * GRID; idx++) {
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        int32_t v = (int32_t)((st >> 36) & 0x7FFULL) - 1024;
        g0[idx] = (double)v * 0.03125;
        g1[idx] = g0[idx];
        i0[idx] = v * 64;
        i1[idx] = i0[idx];
    }

    double *src = g0;
    double *dst = g1;
    int32_t *isrc = i0;
    int32_t *idst = i1;

    for (int s = 0; s < steps; s++) {
        jacobi_step_2d(src, dst, isrc, idst);
        double *tmp = src; src = dst; dst = tmp;
        int32_t *itmp = isrc; isrc = idst; idst = itmp;
    }

    uint64_t acc = 0x6A09E667F3BCC908ULL ^ seed;
    for (int idx = 0; idx < GRID * GRID; idx++) {
        acc = mix64(acc, dbl_bits(src[idx]) ^ (uint64_t)(uint32_t)isrc[idx]);
    }
    return acc;
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }
    int steps = BASE_STEPS / div;
    if (steps < 2) steps = 2;

    uint64_t csum = run_bench(steps, g_seed);
    g_sink = csum;

    const uint64_t expected_full = 0x87AA1791AFA3A36AULL;
    const uint64_t expected_quick = 0x52046820B20175CAULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL stencil_2d_jacobi: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL stencil_2d_jacobi(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH stencil_2d_jacobi checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
