#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define BUF_BYTES 65536
#define BASE_PASSES 32

static volatile uint32_t g_key_seed = 0x61707865u;
static volatile uint64_t g_sink = 0;

static inline uint32_t rotl32(uint32_t x, unsigned n) {
    return (x << n) | (x >> (32u - n));
}

static inline uint32_t load_le32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline void store_le32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFFu);
    p[1] = (uint8_t)((v >> 8) & 0xFFu);
    p[2] = (uint8_t)((v >> 16) & 0xFFu);
    p[3] = (uint8_t)((v >> 24) & 0xFFu);
}

#define CHACHA_QR(a, b, c, d) \
    do { \
        (a) += (b); (d) ^= (a); (d) = rotl32((d), 16u); \
        (c) += (d); (b) ^= (c); (b) = rotl32((b), 12u); \
        (a) += (b); (d) ^= (a); (d) = rotl32((d),  8u); \
        (c) += (d); (b) ^= (c); (b) = rotl32((b),  7u); \
    } while (0)

__attribute__((noinline))
static void chacha20_xor_stream(uint8_t *buf, size_t len, const uint32_t key[8],
                                uint32_t counter, const uint32_t nonce[3], uint32_t c0) {
    for (size_t off = 0; off < len; off += 64) {
        uint32_t s0  = c0,         s1  = 0x3320646Eu, s2  = 0x79622D32u, s3  = 0x6B206574u;
        uint32_t s4  = key[0],     s5  = key[1],      s6  = key[2],      s7  = key[3];
        uint32_t s8  = key[4],     s9  = key[5],      s10 = key[6],      s11 = key[7];
        uint32_t s12 = counter,    s13 = nonce[0],    s14 = nonce[1],    s15 = nonce[2];

        uint32_t x0  = s0,  x1  = s1,  x2  = s2,  x3  = s3;
        uint32_t x4  = s4,  x5  = s5,  x6  = s6,  x7  = s7;
        uint32_t x8  = s8,  x9  = s9,  x10 = s10, x11 = s11;
        uint32_t x12 = s12, x13 = s13, x14 = s14, x15 = s15;

        for (int r = 0; r < 10; r++) {
            CHACHA_QR(x0, x4,  x8, x12);
            CHACHA_QR(x1, x5,  x9, x13);
            CHACHA_QR(x2, x6, x10, x14);
            CHACHA_QR(x3, x7, x11, x15);
            CHACHA_QR(x0, x5, x10, x15);
            CHACHA_QR(x1, x6, x11, x12);
            CHACHA_QR(x2, x7,  x8, x13);
            CHACHA_QR(x3, x4,  x9, x14);
        }

        uint32_t out[16];
        out[0]  = x0 + s0;   out[1]  = x1 + s1;   out[2]  = x2 + s2;   out[3]  = x3 + s3;
        out[4]  = x4 + s4;   out[5]  = x5 + s5;   out[6]  = x6 + s6;   out[7]  = x7 + s7;
        out[8]  = x8 + s8;   out[9]  = x9 + s9;   out[10] = x10 + s10; out[11] = x11 + s11;
        out[12] = x12 + s12; out[13] = x13 + s13; out[14] = x14 + s14; out[15] = x15 + s15;

        uint8_t *blk = buf + off;
        for (int w = 0; w < 16; w++) {
            uint32_t p = load_le32(blk + (size_t)w * 4u);
            store_le32(blk + (size_t)w * 4u, p ^ out[w]);
        }
        counter++;
    }
}

__attribute__((noinline))
static uint64_t run_bench(int passes, uint32_t c0) {
    static uint8_t buf[BUF_BYTES];
    for (size_t i = 0; i < BUF_BYTES; i++) {
        buf[i] = (uint8_t)((i * 131u + 17u) & 0xFFu);
    }

    uint32_t key[8] = {
        0x03020100u, 0x07060504u, 0x0B0A0908u, 0x0F0E0D0Cu,
        0x13121110u, 0x17161514u, 0x1B1A1918u, 0x1F1E1D1Cu
    };
    uint32_t nonce[3] = { 0x09000000u, 0x4A000000u, 0x00000000u };

    for (int p = 0; p < passes; p++) {
        nonce[2] = (uint32_t)p;
        chacha20_xor_stream(buf, BUF_BYTES, key, (uint32_t)(p * 1024 + 1), nonce, c0);
        key[p & 7] ^= load_le32(buf + ((size_t)(p * 64) & (BUF_BYTES - 64)));
    }

    uint64_t h = 0xCBF29CE484222325ULL;
    for (size_t i = 0; i < BUF_BYTES; i += 4) {
        h ^= (uint64_t)load_le32(buf + i);
        h *= 0x100000001B3ULL;
    }
    return h;
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }
    int passes = BASE_PASSES / div;
    if (passes < 1) passes = 1;

    uint64_t csum = run_bench(passes, g_key_seed);
    g_sink = csum;

    const uint64_t expected_full = 0x9C90BE18E63B1EC8ULL;
    const uint64_t expected_quick = 0xDB8445BBD6EF83EEULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL chacha20_stream: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL chacha20_stream(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH chacha20_stream checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
