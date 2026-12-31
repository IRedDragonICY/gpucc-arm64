// 32-bit and 64-bit bitwise rotate idioms (`(u32 << k) | (u32 >> (32 - k))` for k = 1..31,
// `(u64 << k) | (u64 >> (64 - k))` for k = 1..63), testing `rol`/`ror` pattern recognition.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint32_t rotl32_var(uint32_t v, unsigned k) {
    // Caller passes 1 <= k <= 31 (strictly UB-free!)
    return (v << k) | (v >> (32u - k));
}

__attribute__((noinline))
static uint32_t rotr32_var(uint32_t v, unsigned k) {
    return (v >> k) | (v << (32u - k));
}

__attribute__((noinline))
static uint64_t rotl64_var(uint64_t v, unsigned k) {
    // Caller passes 1 <= k <= 63 (strictly UB-free!)
    return (v << k) | (v >> (64u - k));
}

__attribute__((noinline))
static uint64_t rotr64_var(uint64_t v, unsigned k) {
    return (v >> k) | (v << (64u - k));
}

__attribute__((noinline))
static uint64_t const_rotates_mix(uint32_t x, uint64_t y) {
    uint32_t a = (x << 7) | (x >> 25);
    uint32_t b = (a >> 13) | (a << 19);
    uint64_t c = (y << 17) | (y >> 47);
    uint64_t d = (c >> 41) | (c << 23);
    return ((uint64_t)b << 32) ^ d;
}

int main(void) {
    uint32_t v32 = 0x89ABCDEFu * (uint32_t)g_seed;
    uint64_t v64 = 0x0123456789ABCDEFULL * (uint64_t)g_seed;
    uint64_t cks = 0;

    for (unsigned k = 1; k <= 31; ++k) {
        uint32_t l = rotl32_var(v32, k);
        uint32_t r = rotr32_var(l, k);
        if (r != v32) {
            printf("FAIL 08_bitwise_rotate_32_64 u32 k=%u got=0x%08x\n", k, r);
            return 1;
        }
        cks = cks * 131ULL + (uint64_t)l;
    }

    for (unsigned k = 1; k <= 63; ++k) {
        uint64_t l = rotl64_var(v64, k);
        uint64_t r = rotr64_var(l, k);
        if (r != v64) {
            printf("FAIL 08_bitwise_rotate_32_64 u64 k=%u got=0x%016llx\n",
                   k, (unsigned long long)r);
            return 2;
        }
        cks = cks * 257ULL ^ l;
    }

    cks ^= const_rotates_mix(v32, v64);
    printf("OK 08_bitwise_rotate_32_64 checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
