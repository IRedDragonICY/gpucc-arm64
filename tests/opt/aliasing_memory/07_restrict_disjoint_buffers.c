// C99 restrict-qualified disjoint buffer kernels (vector combine, scale-accumulate, stencil).
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static void restrict_axpy_mix(int64_t * restrict dst,
                              const int64_t * restrict a,
                              const int64_t * restrict b,
                              const int64_t * restrict scale_box,
                              size_t n) {
    for (size_t i = 0; i < n; ++i) {
        dst[i] = a[i] * (*scale_box) + b[i] * 3 - (int64_t)i;
    }
}

__attribute__((noinline))
static void restrict_2d_tile(int32_t * restrict out,
                             const int32_t * restrict in,
                             int rows, int cols, int bias) {
    for (int r = 0; r < rows; ++r) {
        for (int c = 0; c < cols; ++c) {
            int idx = r * cols + c;
            out[idx] = in[c * rows + r] * 2 + bias + r - c;
        }
    }
}

int main(void) {
    int64_t a[32], b[32], dst[32];
    int64_t scale = 7 * (int64_t)g_seed;
    for (int i = 0; i < 32; ++i) {
        a[i] = (int64_t)(i * 5 - 20);
        b[i] = (int64_t)(100 - i * 3);
        dst[i] = 0;
    }
    restrict_axpy_mix(dst, a, b, &scale, 32);

    uint64_t cks = 0;
    for (int i = 0; i < 32; ++i) {
        int64_t exp = a[i] * 7 + b[i] * 3 - (int64_t)i;
        if (dst[i] != exp) {
            printf("FAIL 07_restrict_disjoint_buffers i=%d got=%lld exp=%lld\n",
                   i, (long long)dst[i], (long long)exp);
            return 1;
        }
        cks = cks * 131ULL + (uint64_t)dst[i];
    }

    int32_t mat_in[16], mat_out[16];
    for (int i = 0; i < 16; ++i) mat_in[i] = i * 3 + g_seed;
    restrict_2d_tile(mat_out, mat_in, 4, 4, 11);
    for (int r = 0; r < 4; ++r) {
        for (int c = 0; c < 4; ++c) {
            int32_t exp = mat_in[c * 4 + r] * 2 + 11 + r - c;
            if (mat_out[r * 4 + c] != exp) {
                printf("FAIL 07_restrict_disjoint_buffers tile (%d,%d)\n", r, c);
                return 2;
            }
            cks ^= (uint64_t)(uint32_t)mat_out[r * 4 + c] << ((r * 4 + c) & 31);
        }
    }

    printf("OK 07_restrict_disjoint_buffers checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
