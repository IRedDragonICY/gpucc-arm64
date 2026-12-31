#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define N_ROWS 4096
#define MAX_NNZ_PER_ROW 20
#define MAX_NNZ (N_ROWS * MAX_NNZ_PER_ROW)
#define BASE_STEPS 200

static volatile uint64_t g_seed = 0x5BE0CD19137E2179ULL;
static volatile uint64_t g_sink = 0;

static uint64_t dbl_bits(double d) {
    uint64_t u = 0;
    memcpy(&u, &d, sizeof(u));
    return u;
}

__attribute__((noinline))
static void csr_spmv_damped(int n_rows,
                            const int32_t * restrict row_ptr,
                            const int32_t * restrict col_idx,
                            const double * restrict vals,
                            const double * restrict x,
                            double * restrict y) {
    for (int i = 0; i < n_rows; i++) {
        int32_t start = row_ptr[i];
        int32_t end = row_ptr[i + 1];
        double sum = 0.0;
        for (int32_t k = start; k < end; k++) {
            sum = sum + vals[k] * x[col_idx[k]];
        }
        y[i] = 0.5 * x[i] + 0.0625 * sum;
    }
}

__attribute__((noinline))
static uint64_t run_bench(int steps, uint64_t seed) {
    int32_t *row_ptr = (int32_t *)malloc((size_t)(N_ROWS + 1) * sizeof(int32_t));
    int32_t *col_idx = (int32_t *)malloc((size_t)MAX_NNZ * sizeof(int32_t));
    double  *vals    = (double *)malloc((size_t)MAX_NNZ * sizeof(double));
    double  *x0      = (double *)malloc((size_t)N_ROWS * sizeof(double));
    double  *x1      = (double *)malloc((size_t)N_ROWS * sizeof(double));

    if (!row_ptr || !col_idx || !vals || !x0 || !x1) {
        free(row_ptr); free(col_idx); free(vals); free(x0); free(x1);
        return 0;
    }

    uint64_t st = seed;
    int32_t nnz = 0;
    for (int i = 0; i < N_ROWS; i++) {
        row_ptr[i] = nnz;
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        int deg = 5 + (int)((st >> 56) % 15ULL); /* variable 5..19 entries per row */

        /* Diagonal entry */
        col_idx[nnz] = i;
        vals[nnz] = 1.25;
        nnz++;

        for (int d = 1; d < deg; d++) {
            st = st * 6364136223846793005ULL + 1442695040888963407ULL;
            int col = (int)((st >> 32) & (uint64_t)(N_ROWS - 1));
            int32_t w = (int32_t)((st >> 20) & 0x3FULL) - 32;
            col_idx[nnz] = col;
            vals[nnz] = (double)w * (1.0 / 64.0);
            nnz++;
        }

        int32_t init_v = (int32_t)((st >> 10) & 0xFFULL) - 128;
        x0[i] = (double)init_v * (1.0 / 64.0);
        x1[i] = 0.0;
    }
    row_ptr[N_ROWS] = nnz;

    double *cur = x0;
    double *nxt = x1;
    for (int s = 0; s < steps; s++) {
        csr_spmv_damped(N_ROWS, row_ptr, col_idx, vals, cur, nxt);
        double *tmp = cur;
        cur = nxt;
        nxt = tmp;
    }

    uint64_t acc = 0x1F83D9ABFB41BD6BULL ^ (uint64_t)(uint32_t)nnz;
    for (int i = 0; i < N_ROWS; i++) {
        acc ^= dbl_bits(cur[i]) + 0x9E3779B97F4A7C15ULL + (acc << 6) + (acc >> 2);
    }

    free(row_ptr);
    free(col_idx);
    free(vals);
    free(x0);
    free(x1);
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

    const uint64_t expected_full = 0x14D760D22B51DA37ULL;
    const uint64_t expected_quick = 0xDEC24FFE980CCA54ULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL sparse_csr_spmv: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL sparse_csr_spmv(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH sparse_csr_spmv checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
