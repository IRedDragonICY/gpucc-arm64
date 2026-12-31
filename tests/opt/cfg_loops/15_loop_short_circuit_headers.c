// Complex short-circuit (`&&` / `||`) loop headers with out-of-bounds/NULL guards & side effects.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;
static int g_probe_calls = 0;

__attribute__((noinline))
static int probe_positive(int v) {
    g_probe_calls++;
    return v > 0;
}

__attribute__((noinline))
static int64_t merge_short_circuit(const int *a, int na, const int *b, int nb) {
    int i = 0;
    int j = 0;
    int64_t acc = 0;
    // Notice: when i >= na, a[i] MUST NOT be evaluated; when j >= nb, b[j] MUST NOT be evaluated!
    while ((i < na && probe_positive(a[i])) || (j < nb && probe_positive(b[j]))) {
        if (i < na && a[i] > 0) {
            acc = acc * 3 + a[i];
            i++;
        } else if (j < nb && b[j] > 0) {
            acc = acc * 5 + b[j];
            j++;
        }
    }
    return acc + (int64_t)(i * 100 + j * 10);
}

int main(void) {
    int s = g_seed;
    int a[5] = {3 * s, 7 * s, 2 * s, 0, 99};
    int b[4] = {4 * s, 6 * s, -1, 88};

    g_probe_calls = 0;
    int64_t r1 = merge_short_circuit(a, 5, b, 4);
    // Consumes a[0..2] (3 items, stops at a[3]==0), then b[0..1] (2 items, stops at b[2]==-1)
    // i ends at 3, j ends at 2
    if ((r1 % 1000) < 0 || g_probe_calls == 0) {
        printf("FAIL 15_short_circuit_loop_headers r1=%lld calls=%d\n",
               (long long)r1, g_probe_calls);
        return 1;
    }

    // Zero-length with NULL pointers: short-circuit i < 0 && ... MUST NOT dereference NULL!
    int prev_calls = g_probe_calls;
    int64_t r0 = merge_short_circuit(NULL, 0, NULL, 0);
    if (r0 != 0 || g_probe_calls != prev_calls) {
        printf("FAIL 15_short_circuit_loop_headers NULL short-circuit broken\n");
        return 2;
    }

    uint64_t cks = (uint64_t)r1 ^ ((uint64_t)(uint32_t)g_probe_calls << 24);
    printf("OK 15_short_circuit_loop_headers checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
