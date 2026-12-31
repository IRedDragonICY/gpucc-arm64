#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define BASE_ITERS 640000

static volatile uint32_t g_seed = 0x7F4A7C15u;
static volatile uint64_t g_sink = 0;

static inline uint32_t layer1_clamp_u32(uint32_t x, uint32_t lo, uint32_t hi, uint32_t dead_tag) {
    (void)dead_tag;
    if (x < lo) return lo;
    if (x > hi) return hi;
    return x;
}

static inline uint32_t layer2_affine(uint32_t x, uint32_t scale, uint32_t bias, int mode) {
    if (mode == 0) {
        return x + bias;
    } else if (mode == 1) {
        return x * scale + bias;
    }
    return (x ^ scale) - bias;
}

static inline uint32_t layer3_rotmix(uint32_t a, uint32_t b, unsigned shift) {
    uint32_t s = (shift & 15u) + 1u;
    uint32_t r = (a << s) | (a >> (32u - s));
    return r ^ (b * 0x9E3779B1u);
}

static inline uint32_t layer4_window_fold(uint32_t v, uint32_t salt, int fast_path) {
    uint32_t lo = layer1_clamp_u32(v & 0xFFFFu, 16u, 65000u, salt ^ 0xDEADu);
    uint32_t hi = layer1_clamp_u32(v >> 16, 8u, 64000u, salt ^ 0xBEEFu);
    if (fast_path) {
        return layer2_affine(lo, 3u, 17u, 1) ^ layer2_affine(hi, 5u, 29u, 1);
    }
    return layer2_affine(lo + hi, 7u, 11u, 2);
}

static inline uint32_t layer5_step(uint32_t state, uint32_t idx, uint32_t key) {
    uint32_t folded = layer4_window_fold(state ^ idx, key, 1);
    uint32_t mixed  = layer3_rotmix(folded, idx + key, 7u);
    return layer2_affine(mixed, 9u, 0x27D4EB2Fu, 1);
}

static inline uint32_t layer6_pipeline(uint32_t state, uint32_t idx, uint32_t key, uint32_t unused_hint) {
    uint32_t a = layer5_step(state, idx, key);
    uint32_t b = layer3_rotmix(a, state ^ key, 11u);
    return layer1_clamp_u32(b & 0x00FFFFFFu, 32u, 0x00FFFF00u, unused_hint) ^ (a & 0xFF000000u);
}

__attribute__((noinline))
static uint64_t run_inline_chain(int iters, uint32_t seed) {
    uint32_t st0 = seed;
    uint32_t st1 = seed ^ 0x85EBCA6Bu;
    uint64_t acc = 0x165667B19E3779F9ULL;

    for (int i = 0; i < iters; i++) {
        uint32_t u = (uint32_t)i;
        st0 = layer6_pipeline(st0, u, 0xC2B2AE35u, u * 13u);
        st1 = layer6_pipeline(st1 ^ (st0 >> 3), u + 1u, 0x27D4EB2Fu, u * 29u);
        acc += (uint64_t)(st0 ^ st1);
    }
    return acc ^ ((uint64_t)st0 << 32) ^ (uint64_t)st1;
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }
    int iters = BASE_ITERS / div;
    if (iters < 1000) iters = 1000;

    uint64_t csum = run_inline_chain(iters, g_seed);
    g_sink = csum;

    const uint64_t expected_full = 0x36C2DD2081CEEB29ULL;
    const uint64_t expected_quick = 0xC24D9CBE2261B5C4ULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL inline_call_chain: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL inline_call_chain(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH inline_call_chain checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
