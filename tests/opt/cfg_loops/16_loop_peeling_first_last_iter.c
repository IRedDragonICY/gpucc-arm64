// Loop peeling & unswitching torture: first-iteration (i == 0), last-iteration (i == n - 1),
// and loop-invariant boolean flag (`mode_flag`) inside loop body across n = 0, 1, 2, 19.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t boundary_peel_unswitch(const int *in, int *out, int n, int mode_flag) {
    int64_t acc = 0;
    for (int i = 0; i < n; ++i) {
        int left  = (i == 0)     ? 100 : in[i - 1];
        int right = (i == n - 1) ? 200 : in[i + 1];
        int v;
        if (mode_flag) {
            v = left + in[i] * 2 + right;
        } else {
            v = right - left + in[i];
        }
        out[i] = v;
        acc += (int64_t)v * (int64_t)(i + 1);
    }
    return acc;
}

int main(void) {
    int s = g_seed;
    int in[24], out[24];
    for (int i = 0; i < 24; ++i) in[i] = (i * 5 + 3) * s;

    uint64_t cks = 0x1616ULL;
    static const int lens[] = {0, 1, 2, 3, 19};
    for (int li = 0; li < 5; ++li) {
        int n = lens[li];
        for (int mf = 0; mf <= 1; ++mf) {
            int64_t got = boundary_peel_unswitch(in, out, n, mf);
            int64_t exp = 0;
            for (int i = 0; i < n; ++i) {
                int l = (i == 0) ? 100 : in[i - 1];
                int r = (i == n - 1) ? 200 : in[i + 1];
                int ev = mf ? (l + in[i] * 2 + r) : (r - l + in[i]);
                if (out[i] != ev) {
                    printf("FAIL 16_loop_peeling_first_last_iter n=%d mf=%d i=%d\n", n, mf, i);
                    return 1;
                }
                exp += (int64_t)ev * (int64_t)(i + 1);
            }
            if (got != exp) {
                printf("FAIL 16_loop_peeling_first_last_iter sum n=%d mf=%d\n", n, mf);
                return 2;
            }
            cks = cks * 131ULL + (uint64_t)got + (uint64_t)(n * 2 + mf);
        }
    }

    printf("OK 16_loop_peeling_first_last_iter checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
