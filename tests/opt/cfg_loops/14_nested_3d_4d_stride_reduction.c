// Deeply nested 4D loop with outer invariant strides, middle accumulators, and inner reductions.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t tensor4d_contract(const int32_t *t, const int32_t *w,
                                 int d0, int d1, int d2, int d3) {
    int s2 = d3;
    int s1 = d2 * s2;
    int s0 = d1 * s1;
    int64_t grand = 0;

    for (int i0 = 0; i0 < d0; ++i0) {
        int base0 = i0 * s0;
        int64_t plane_acc = 0;
        for (int i1 = 0; i1 < d1; ++i1) {
            int base1 = base0 + i1 * s1;
            for (int i2 = 0; i2 < d2; ++i2) {
                int base2 = base1 + i2 * s2;
                int64_t dot = 0;
                for (int i3 = 0; i3 < d3; ++i3) {
                    dot += (int64_t)t[base2 + i3] * (int64_t)w[i2 * d3 + i3];
                }
                plane_acc += dot * (int64_t)(i1 + 1);
            }
        }
        grand += plane_acc - (int64_t)(i0 * 17);
    }
    return grand;
}

int main(void) {
    enum { D0 = 3, D1 = 4, D2 = 5, D3 = 6 };
    int32_t t[D0 * D1 * D2 * D3];
    int32_t w[D2 * D3];
    int s = g_seed;

    for (int i = 0; i < D0 * D1 * D2 * D3; ++i) {
        t[i] = ((i * 19 + 7) % 41 - 20) * s;
    }
    for (int i = 0; i < D2 * D3; ++i) {
        w[i] = ((i * 13 + 3) % 17 - 8) * s;
    }

    int64_t got = tensor4d_contract(t, w, D0, D1, D2, D3);

    int64_t exp = 0;
    for (int i0 = 0; i0 < D0; ++i0) {
        int64_t p = 0;
        for (int i1 = 0; i1 < D1; ++i1) {
            for (int i2 = 0; i2 < D2; ++i2) {
                int64_t d = 0;
                for (int i3 = 0; i3 < D3; ++i3) {
                    int idx = ((i0 * D1 + i1) * D2 + i2) * D3 + i3;
                    d += (int64_t)t[idx] * (int64_t)w[i2 * D3 + i3];
                }
                p += d * (int64_t)(i1 + 1);
            }
        }
        exp += p - (int64_t)(i0 * 17);
    }

    if (got != exp) {
        printf("FAIL 14_nested_3d_4d_stride_reduction got=%lld exp=%lld\n",
               (long long)got, (long long)exp);
        return 1;
    }

    printf("OK 14_nested_3d_4d_stride_reduction checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
