// Callee-saved register integrity (RBX, R12, R13, R14, R15 + RBP):
// 4-level deep call chain where every level promotes 5+ hot loop locals into callee-saved
// registers and checks exact live magic constants after each nested call returns!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint64_t level4_leaf(uint64_t seed) {
    uint64_t a = seed ^ 0x44440001ULL;
    uint64_t b = seed ^ 0x44440002ULL;
    uint64_t c = seed ^ 0x44440003ULL;
    uint64_t d = seed ^ 0x44440004ULL;
    uint64_t e = seed ^ 0x44440005ULL;
    for (int i = 0; i < 16; ++i) {
        a = a * 3ULL + b + (uint64_t)i;
        b = b * 5ULL ^ c;
        c = c + d * 7ULL;
        d = d ^ (e + a);
        e = e * 11ULL + b;
    }
    return a ^ b ^ c ^ d ^ e;
}

__attribute__((noinline))
static uint64_t level3_frame(uint64_t seed, int *err) {
    uint64_t k1 = 0x3333111122223333ULL + seed;
    uint64_t k2 = 0x3333444455556666ULL + seed * 3ULL;
    uint64_t k3 = 0x3333777788889999ULL + seed * 5ULL;
    uint64_t k4 = 0x3333AAAABBBBCCCCULL + seed * 7ULL;
    uint64_t k5 = 0x3333DDDDEEEEFFFFULL + seed * 9ULL;
    uint64_t acc = 0;
    for (int i = 0; i < 6; ++i) {
        acc ^= level4_leaf(seed + (uint64_t)i) + k1 + k2 + k3 + k4 + k5;
        k1 += 1ULL; k2 += 2ULL; k3 += 3ULL; k4 += 4ULL; k5 += 5ULL;
    }
    if (k1 != 0x3333111122223333ULL + seed + 6ULL ||
        k5 != 0x3333DDDDEEEEFFFFULL + seed * 9ULL + 30ULL) {
        *err = 3;
    }
    return acc;
}

__attribute__((noinline))
static uint64_t level2_frame(uint64_t seed, int *err) {
    uint64_t m1 = 0x2222010101010101ULL ^ seed;
    uint64_t m2 = 0x2222020202020202ULL ^ seed;
    uint64_t m3 = 0x2222030303030303ULL ^ seed;
    uint64_t m4 = 0x2222040404040404ULL ^ seed;
    uint64_t m5 = 0x2222050505050505ULL ^ seed;
    uint64_t acc = 0;
    for (int i = 0; i < 5; ++i) {
        uint64_t sub = level3_frame(seed + (uint64_t)(i * 11), err);
        acc = (acc * 131ULL) ^ sub ^ m1 ^ m2 ^ m3 ^ m4 ^ m5;
    }
    if (m1 != (0x2222010101010101ULL ^ seed) ||
        m2 != (0x2222020202020202ULL ^ seed) ||
        m3 != (0x2222030303030303ULL ^ seed) ||
        m4 != (0x2222040404040404ULL ^ seed) ||
        m5 != (0x2222050505050505ULL ^ seed)) {
        *err = 2;
    }
    return acc;
}

__attribute__((noinline))
static uint64_t level1_root(uint64_t seed, int *err) {
    uint64_t r1 = 0xCAFE000000000001ULL * seed;
    uint64_t r2 = 0xCAFE000000000002ULL * seed;
    uint64_t r3 = 0xCAFE000000000003ULL * seed;
    uint64_t r4 = 0xCAFE000000000004ULL * seed;
    uint64_t r5 = 0xCAFE000000000005ULL * seed;
    uint64_t acc = 0;
    for (int i = 0; i < 4; ++i) {
        acc ^= level2_frame(seed + (uint64_t)i, err) + r1 + r2 + r3 + r4 + r5;
    }
    if (r1 != 0xCAFE000000000001ULL * seed ||
        r2 != 0xCAFE000000000002ULL * seed ||
        r3 != 0xCAFE000000000003ULL * seed ||
        r4 != 0xCAFE000000000004ULL * seed ||
        r5 != 0xCAFE000000000005ULL * seed) {
        *err = 1;
    }
    return acc;
}

int main(void) {
    int err = 0;
    uint64_t cks = level1_root((uint64_t)g_seed, &err);
    if (err != 0) {
        printf("FAIL 03_callee_saved_register_integrity clobbered at level %d\n", err);
        return err;
    }

    printf("OK 03_callee_saved_register_integrity checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
