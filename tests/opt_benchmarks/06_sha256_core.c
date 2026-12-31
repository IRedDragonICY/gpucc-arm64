#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define DATA_SIZE (1024 * 1024)
#define BASE_PASSES 2

static volatile uint32_t g_iv0 = 0x6A09E667u;
static volatile uint64_t g_sink = 0;

static const uint32_t K256[64] = {
    0x428A2F98u, 0x71374491u, 0xB5C0FBCFu, 0xE9B5DBA5u,
    0x3956C25Bu, 0x59F111F1u, 0x923F82A4u, 0xAB1C5ED5u,
    0xD807AA98u, 0x12835B01u, 0x243185BEu, 0x550C7DC3u,
    0x72BE5D74u, 0x80DEB1FEu, 0x9BDC06A7u, 0xC19BF174u,
    0xE49B69C1u, 0xEFBE4786u, 0x0FC19DC6u, 0x240CA1CCu,
    0x2DE92C6Fu, 0x4A7484AAu, 0x5CB0A9DCu, 0x76F988DAu,
    0x983E5152u, 0xA831C66Du, 0xB00327C8u, 0xBF597FC7u,
    0xC6E00BF3u, 0xD5A79147u, 0x06CA6351u, 0x14292967u,
    0x27B70A85u, 0x2E1B2138u, 0x4D2C6DFCu, 0x53380D13u,
    0x650A7354u, 0x766A0ABBu, 0x81C2C92Eu, 0x92722C85u,
    0xA2BFE8A1u, 0xA81A664Bu, 0xC24B8B70u, 0xC76C51A3u,
    0xD192E819u, 0xD6990624u, 0xF40E3585u, 0x106AA070u,
    0x19A4C116u, 0x1E376C08u, 0x2748774Cu, 0x34B0BCB5u,
    0x391C0CB3u, 0x4ED8AA4Au, 0x5B9CCA4Fu, 0x682E6FF3u,
    0x748F82EEu, 0x78A5636Fu, 0x84C87814u, 0x8CC70208u,
    0x90BEFFFAu, 0xA4506CEBu, 0xBEF9A3F7u, 0xC67178F2u
};

static inline uint32_t rotr32(uint32_t x, unsigned n) {
    return (x >> n) | (x << (32u - n));
}

__attribute__((noinline))
static void sha256_blocks(uint32_t state[8], const uint8_t *data, size_t num_blocks) {
    uint32_t w[64];
    for (size_t b = 0; b < num_blocks; b++) {
        const uint8_t *p = data + b * 64u;
        for (int i = 0; i < 16; i++) {
            w[i] = ((uint32_t)p[i * 4 + 0] << 24) |
                   ((uint32_t)p[i * 4 + 1] << 16) |
                   ((uint32_t)p[i * 4 + 2] <<  8) |
                   ((uint32_t)p[i * 4 + 3]);
        }
        for (int i = 16; i < 64; i++) {
            uint32_t s0 = rotr32(w[i - 15], 7u) ^ rotr32(w[i - 15], 18u) ^ (w[i - 15] >> 3);
            uint32_t s1 = rotr32(w[i - 2], 17u) ^ rotr32(w[i - 2], 19u) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }

        uint32_t a = state[0], bb = state[1], c = state[2], d = state[3];
        uint32_t e = state[4], f  = state[5], g = state[6], h = state[7];

        for (int i = 0; i < 64; i++) {
            uint32_t S1 = rotr32(e, 6u) ^ rotr32(e, 11u) ^ rotr32(e, 25u);
            uint32_t ch = (e & f) ^ ((~e) & g);
            uint32_t temp1 = h + S1 + ch + K256[i] + w[i];
            uint32_t S0 = rotr32(a, 2u) ^ rotr32(a, 13u) ^ rotr32(a, 22u);
            uint32_t maj = (a & bb) ^ (a & c) ^ (bb & c);
            uint32_t temp2 = S0 + maj;

            h = g;
            g = f;
            f = e;
            e = d + temp1;
            d = c;
            c = bb;
            bb = a;
            a = temp1 + temp2;
        }

        state[0] += a; state[1] += bb; state[2] += c; state[3] += d;
        state[4] += e; state[5] += f;  state[6] += g; state[7] += h;
    }
}

__attribute__((noinline))
static uint64_t run_bench(size_t total_blocks, int passes, uint32_t iv0) {
    uint8_t *buf = (uint8_t *)malloc(DATA_SIZE);
    if (!buf) return 0;

    uint32_t st = 0x13579BDFu ^ iv0;
    for (size_t i = 0; i < DATA_SIZE; i++) {
        st = st * 1664525u + 1013904223u;
        buf[i] = (uint8_t)(st >> 24);
    }

    uint32_t h[8] = {
        iv0,        0xBB67AE85u, 0x3C6EF372u, 0xA54FF53Au,
        0x510E527Fu, 0x9B05688Cu, 0x1F83D9ABu, 0x5BE0CD19u
    };

    for (int p = 0; p < passes; p++) {
        buf[(size_t)(p * 4099) & (DATA_SIZE - 1)] ^= (uint8_t)(h[p & 7] & 0xFFu);
        sha256_blocks(h, buf, total_blocks);
    }

    free(buf);
    uint64_t lo = ((uint64_t)(h[0] ^ h[2] ^ h[4] ^ h[6]));
    uint64_t hi = ((uint64_t)(h[1] ^ h[3] ^ h[5] ^ h[7]));
    return (hi << 32) | lo;
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }

    size_t total_blocks = DATA_SIZE / 64u;
    int passes = BASE_PASSES;
    if (div > 1) {
        size_t total_work = total_blocks * (size_t)BASE_PASSES / (size_t)div;
        if (total_work < 64u) total_work = 64u;
        passes = 1;
        if (total_work > total_blocks) {
            passes = (int)(total_work / total_blocks);
        } else {
            total_blocks = total_work;
        }
    }

    uint64_t csum = run_bench(total_blocks, passes, g_iv0);
    g_sink = csum;

    const uint64_t expected_full = 0x01256B150058C638ULL;
    const uint64_t expected_quick = 0x7EF817FA45772607ULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL sha256_core: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL sha256_core(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH sha256_core checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
