// Loop unrolling & vectorization epilogue remainder sweep across exact boundary trip counts:
// n in {0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65}.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t kernel_reduce_and_transform(int32_t *out, const int32_t *a, const int32_t *b, int n) {
    int64_t sum = 0;
    for (int i = 0; i < n; ++i) {
        int32_t v = a[i] * 3 - b[i] * 2 + (i & 7);
        out[i] = v;
        sum += (int64_t)v;
    }
    return sum;
}

int main(void) {
    static const int trips[] = {
        0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65
    };
    int s = g_seed;
    int32_t a[72], b[72], out[72];
    for (int i = 0; i < 72; ++i) {
        a[i] = (i * 11 - 90) * s;
        b[i] = (i * 5 + 13) * s;
    }

    uint64_t cks = 0x7007ULL;
    int num_cases = (int)(sizeof(trips) / sizeof(trips[0]));
    for (int tc = 0; tc < num_cases; ++tc) {
        int n = trips[tc];
        for (int i = 0; i < 72; ++i) out[i] = -999999;

        int64_t got = kernel_reduce_and_transform(out, a, b, n);

        int64_t exp = 0;
        for (int i = 0; i < n; ++i) {
            int32_t ev = a[i] * 3 - b[i] * 2 + (i & 7);
            if (out[i] != ev) {
                printf("FAIL 07_unroll_remainder_trip_sweep n=%d i=%d got=%d exp=%d\n",
                       n, i, out[i], ev);
                return 1;
            }
            exp += (int64_t)ev;
        }
        // Sentinel guard past n must remain untouched!
        if (out[n] != -999999) {
            printf("FAIL 07_unroll_remainder_trip_sweep overrun at n=%d val=%d\n", n, out[n]);
            return 2;
        }
        if (got != exp) {
            printf("FAIL 07_unroll_remainder_trip_sweep sum n=%d got=%lld exp=%lld\n",
                   n, (long long)got, (long long)exp);
            return 3;
        }
        cks = cks * 131ULL + (uint64_t)got + (uint64_t)n;
    }

    printf("OK 07_unroll_remainder_trip_sweep checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
