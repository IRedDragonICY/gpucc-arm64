// Bit-manipulation builtins: clz/clzll (guarded x != 0!), ctz/ctzll (guarded x != 0!),
// ffs/ffsll (including 0!), popcount/popcountll (including 0 and ~0ULL), bswap16/32/64.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint64_t probe_bit_builtins_32(uint32_t x) {
    int f = __builtin_ffs((int)x);
    int p = __builtin_popcount(x);
    int lz = (x != 0u) ? __builtin_clz(x) : 32;
    int tz = (x != 0u) ? __builtin_ctz(x) : 32;
    uint16_t b16 = __builtin_bswap16((uint16_t)(x & 0xFFFFu));
    uint32_t b32 = __builtin_bswap32(x);
    return ((uint64_t)(uint32_t)f + ((uint64_t)(uint32_t)p << 8)
         + ((uint64_t)(uint32_t)lz << 16) + ((uint64_t)(uint32_t)tz << 24)
         + ((uint64_t)b16 << 32)) ^ (uint64_t)b32;
}

__attribute__((noinline))
static uint64_t probe_bit_builtins_64(uint64_t x) {
    int f = __builtin_ffsll((long long)x);
    int p = __builtin_popcountll(x);
    int lz = (x != 0ULL) ? __builtin_clzll(x) : 64;
    int tz = (x != 0ULL) ? __builtin_ctzll(x) : 64;
    uint64_t b64 = __builtin_bswap64(x);
    return b64 ^ ((uint64_t)(uint32_t)f) ^ ((uint64_t)(uint32_t)p << 10)
               ^ ((uint64_t)(uint32_t)lz << 20) ^ ((uint64_t)(uint32_t)tz << 30);
}

int main(void) {
    uint32_t s = (uint32_t)g_seed;

    // Spot check exact identities
    if (__builtin_ffs(0) != 0 || __builtin_ffsll(0LL) != 0) return 1;
    if (__builtin_popcount(0u) != 0 || __builtin_popcountll(~0ULL) != 64) return 2;
    if (__builtin_bswap16((uint16_t)(0x1234u * s)) != 0x3412u) return 3;
    if (__builtin_bswap32(0x12345678u * s) != 0x78563412u) return 4;
    if (__builtin_bswap64(0x0123456789ABCDEFULL * s) != 0xEFCDAB8967452301ULL) return 5;

    uint64_t cks = 0;
    // Sweep 0 and all single-bit + multi-bit patterns
    cks = cks * 131ULL + probe_bit_builtins_32(0u);
    cks = cks * 131ULL + probe_bit_builtins_64(0ULL);
    for (unsigned b = 0; b < 32; ++b) {
        uint32_t v = (1u << b) * s;
        if (__builtin_clz(v) != (int)(31u - b) || __builtin_ctz(v) != (int)b ||
            __builtin_ffs((int)v) != (int)(b + 1u) || __builtin_popcount(v) != 1) {
            printf("FAIL 14_bit_builtins_clz_ctz_pop_bswap u32 bit %u\n", b);
            return 6;
        }
        cks = cks * 131ULL + probe_bit_builtins_32(v ^ (v >> 3));
    }
    for (unsigned b = 0; b < 64; ++b) {
        uint64_t v = (1ULL << b) * (uint64_t)s;
        if (__builtin_clzll(v) != (int)(63u - b) || __builtin_ctzll(v) != (int)b ||
            __builtin_ffsll((long long)v) != (int)(b + 1u) || __builtin_popcountll(v) != 1) {
            printf("FAIL 14_bit_builtins_clz_ctz_pop_bswap u64 bit %u\n", b);
            return 7;
        }
        cks = cks * 257ULL + probe_bit_builtins_64(v | 0xA5ULL);
    }

    printf("OK 14_bit_builtins_clz_ctz_pop_bswap checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
