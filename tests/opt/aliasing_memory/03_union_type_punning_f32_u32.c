// Union type-punning between uint32_t/float and uint64_t/double interleaved with FP ops.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

union Pun32 {
    uint32_t u;
    float    f;
};

union Pun64 {
    uint64_t u;
    double   d;
};

__attribute__((noinline))
static float scale_pow2_via_union(float x, int exp_delta) {
    union Pun32 p;
    p.f = x;
    uint32_t exp_bits = (p.u >> 23) & 0xFFu;
    exp_bits = (uint32_t)((int)exp_bits + exp_delta) & 0xFFu;
    p.u = (p.u & 0x807FFFFFu) | (exp_bits << 23);
    return p.f + 1.0f;
}

__attribute__((noinline))
static uint64_t double_ulp_walk(double start, int steps) {
    union Pun64 p;
    p.d = start;
    uint64_t acc = 0;
    for (int i = 0; i < steps; ++i) {
        p.u += (uint64_t)(i + 1);
        double doubled = p.d * 2.0;
        p.d = doubled * 0.5;
        acc ^= p.u + ((uint64_t)i << 17);
    }
    return acc;
}

int main(void) {
    float base = 1.5f * (float)g_seed;
    float r1 = scale_pow2_via_union(base, 3); // 1.5 * 8 + 1 = 13.0
    if (r1 != 13.0f) {
        printf("FAIL 03_union_type_punning_f32_u32 r1=%g\n", (double)r1);
        return 1;
    }

    float r2 = scale_pow2_via_union(-2.25f * (float)g_seed, 2); // -2.25 * 4 + 1 = -8.0
    if (r2 != -8.0f) {
        printf("FAIL 03_union_type_punning_f32_u32 r2=%g\n", (double)r2);
        return 2;
    }

    union Pun32 chk;
    chk.f = r1 - r2; // 21.0f = 0x41a80000
    if (chk.u != 0x41a80000u) {
        printf("FAIL 03_union_type_punning_f32_u32 bits=0x%08x\n", chk.u);
        return 3;
    }

    uint64_t w = double_ulp_walk(1.0 * (double)g_seed, 32);
    uint64_t cks = w ^ (uint64_t)chk.u;
    printf("OK 03_union_type_punning_f32_u32 checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
