// Loop-carried RAW, WAR, and WAW memory dependencies:
// `a[i] = a[i-1] + a[i+1]` (distance-1 RAW + distance-1 WAR) and `b[i+2] = b[i] ^ 0x5A` (distance-2 RAW).
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static void raw_war_gauss_seidel_step(int64_t *a, int n) {
    for (int i = 1; i < n - 1; ++i) {
        a[i] = (a[i - 1] + a[i + 1]) / 2 + (int64_t)(i & 3);
    }
}

__attribute__((noinline))
static void distance2_xor_feedback(uint32_t *b, int n) {
    for (int i = 0; i < n - 2; ++i) {
        b[i + 2] = (b[i] ^ 0x5Au) + (b[i + 1] & 0xFFu);
    }
}

__attribute__((noinline))
static void waw_window_overwrite(int32_t *c, int n) {
    for (int i = 0; i < n - 1; ++i) {
        c[i] = c[i] + i * 3;
        c[i + 1] = c[i] ^ 0x1F;
    }
}

int main(void) {
    int s = g_seed;
    int64_t a[32], a_ref[32];
    uint32_t b[32], b_ref[32];
    int32_t c[32], c_ref[32];

    for (int i = 0; i < 32; ++i) {
        a[i] = a_ref[i] = (int64_t)(i * i + 7) * s;
        b[i] = b_ref[i] = (uint32_t)(i * 29 + 11) * (uint32_t)s;
        c[i] = c_ref[i] = (i * 13 - 40) * s;
    }

    raw_war_gauss_seidel_step(a, 32);
    for (int i = 1; i < 31; ++i) {
        a_ref[i] = (a_ref[i - 1] + a_ref[i + 1]) / 2 + (int64_t)(i & 3);
    }

    distance2_xor_feedback(b, 32);
    for (int i = 0; i < 30; ++i) {
        b_ref[i + 2] = (b_ref[i] ^ 0x5Au) + (b_ref[i + 1] & 0xFFu);
    }

    waw_window_overwrite(c, 32);
    for (int i = 0; i < 31; ++i) {
        c_ref[i] = c_ref[i] + i * 3;
        c_ref[i + 1] = c_ref[i] ^ 0x1F;
    }

    uint64_t cks = 0;
    for (int i = 0; i < 32; ++i) {
        if (a[i] != a_ref[i] || b[i] != b_ref[i] || c[i] != c_ref[i]) {
            printf("FAIL 08_loop_carried_raw_war_waw mismatch at i=%d\n", i);
            return 1;
        }
        cks = cks * 137ULL + (uint64_t)a[i] + (uint64_t)b[i] + (uint64_t)(uint32_t)c[i];
    }

    printf("OK 08_loop_carried_raw_war_waw checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
