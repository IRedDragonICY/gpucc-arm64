// Non-unit strides (+= 3, += 7, -= 5) and multiple coupled induction variables
// (i += 1, p += 3, q -= 2, mask <<= 1) testing LSR (Loop Strength Reduction) soundness.
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t strided_3_7_5(int n) {
    int64_t acc = 0;
    for (int i = 0; i < n; i += 3) {
        acc += (int64_t)(i * 5 + 1);
    }
    for (int j = 2; j <= n; j += 7) {
        acc += (int64_t)(j * 11 - 3);
    }
    for (int k = n; k > -12; k -= 5) {
        acc += (int64_t)(k * 3 + 9);
    }
    return acc;
}

__attribute__((noinline))
static uint64_t coupled_ivs_walk(const int32_t *buf, int trips) {
    const int32_t *p = buf;
    const int32_t *q = buf + 60;
    uint64_t mask = 1ULL;
    uint32_t lin = 100u;
    uint64_t acc = 0;

    for (int i = 0; i < trips; ++i, p += 3, q -= 2, mask <<= 1, lin += 13u) {
        uint64_t term = (uint64_t)(uint32_t)(*p) + (uint64_t)(uint32_t)(*q) * 3ULL;
        acc ^= (term + (uint64_t)lin) ^ mask;
    }
    // Live-out verification of ALL coupled induction variables!
    ptrdiff_t dp = p - buf;
    ptrdiff_t dq = q - buf;
    return acc + (uint64_t)dp * 1000ULL + (uint64_t)dq * 100000ULL + mask + (uint64_t)lin;
}

int main(void) {
    int s = g_seed;
    int64_t s1 = strided_3_7_5(50 * s);
    int64_t s2 = strided_3_7_5(53 * s);
    if (s1 == s2) {
        printf("FAIL 06_non_unit_strides_and_coupled_ivs s1==s2\n");
        return 1;
    }

    int32_t buf[64];
    for (int i = 0; i < 64; ++i) buf[i] = (i * 17 + 5) * s;

    uint64_t got = coupled_ivs_walk(buf, 18);

    // Reference check
    uint64_t exp_acc = 0;
    for (int i = 0; i < 18; ++i) {
        uint64_t term = (uint64_t)(uint32_t)buf[i * 3] + (uint64_t)(uint32_t)buf[60 - i * 2] * 3ULL;
        exp_acc ^= (term + (uint64_t)(100u + (uint32_t)i * 13u)) ^ (1ULL << i);
    }
    uint64_t exp = exp_acc + 54ULL * 1000ULL + 24ULL * 100000ULL + (1ULL << 18) + (100ULL + 18ULL * 13ULL);
    if (got != exp) {
        printf("FAIL 06_non_unit_strides_and_coupled_ivs got=0x%llx exp=0x%llx\n",
               (unsigned long long)got, (unsigned long long)exp);
        return 2;
    }

    uint64_t cks = got ^ (uint64_t)s1 ^ ((uint64_t)s2 << 7);
    printf("OK 06_non_unit_strides_and_coupled_ivs checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
