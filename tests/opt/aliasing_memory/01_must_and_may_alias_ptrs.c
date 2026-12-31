// Dynamic must-alias (p == q) and may-alias (p != q) pointer torture across loops and stores.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

static uint64_t mix64(uint64_t h, uint64_t v) {
    h ^= v + 0x9e3779b97f4a7c15ULL + (h << 6) + (h >> 2);
    return h;
}

__attribute__((noinline))
static int alias_step(int *p, int *q, int k) {
    *p = k * 3 + 1;
    *q = *q + 5;
    int a = *p;
    *q = k - 7;
    int b = *p;
    return a * 17 + b;
}

__attribute__((noinline))
static int64_t alias_array_walk(int *arr, int n, int idx_a, int idx_b) {
    int64_t acc = 0;
    for (int r = 0; r < 6; ++r) {
        int *p = &arr[(idx_a + r) % n];
        int *q = &arr[(idx_b + r * 2) % n];
        *p += r + 2;
        int snap = *q;
        *q = snap ^ (r * 13 + 3);
        acc += (int64_t)(*p) * 3 + (int64_t)(*q);
    }
    return acc;
}

int main(void) {
    int s = g_seed;
    uint64_t cks = 0x1001ULL;

    int x = 10 * s;
    int y = 20 * s;

    // Must-alias: p and q point to x
    int r_same = alias_step(&x, &x, 4 * s);
    // *p = 13; *q = 18; a = 18; *q = -3; b = -3 -> 18*17 - 3 = 303
    if (r_same != 303 || x != -3) {
        printf("FAIL 01_must_and_may_alias_ptrs same r=%d x=%d\n", r_same, x);
        return 1;
    }
    cks = mix64(cks, (uint64_t)(uint32_t)r_same);

    // Disjoint: p -> x, q -> y
    x = 10 * s;
    y = 20 * s;
    int r_diff = alias_step(&x, &y, 4 * s);
    // *p = 13; *q = 25; a = 13; *q = -3; b = 13 -> 13*17 + 13 = 234
    if (r_diff != 234 || x != 13 || y != -3) {
        printf("FAIL 01_must_and_may_alias_ptrs diff r=%d x=%d y=%d\n", r_diff, x, y);
        return 2;
    }
    cks = mix64(cks, (uint64_t)(uint32_t)r_diff);

    int buf[8];
    for (int i = 0; i < 8; ++i) buf[i] = (i + 1) * 11 * s;
    for (int ia = 0; ia < 8; ++ia) {
        for (int ib = 0; ib < 8; ++ib) {
            int64_t w = alias_array_walk(buf, 8, ia, ib);
            cks = mix64(cks, (uint64_t)w);
        }
    }

    printf("OK 01_must_and_may_alias_ptrs checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
