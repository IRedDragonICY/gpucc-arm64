#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define BUF_LEN (1024 * 1024)
#define BASE_REPS 2

static volatile uint32_t g_crc_init = 0xFFFFFFFFu;
static volatile uint64_t g_sink = 0;

static const uint32_t CRC32_NIBBLE[16] = {
    0x00000000u, 0x1DB71064u, 0x3B6E20C8u, 0x26D930ACu,
    0x76DC4190u, 0x6B6B51F4u, 0x4DB26158u, 0x5005713Cu,
    0xEDB88320u, 0xF00F9344u, 0xD6D6A3E8u, 0xCB61B38Cu,
    0x9B64C2B0u, 0x86D3D2D4u, 0xA00AE278u, 0xBDBDF21Cu
};

__attribute__((noinline))
static uint32_t crc32_nibble_and_bitwise(const uint8_t *buf, size_t len, uint32_t crc_init) {
    uint32_t crc = crc_init;
    size_t split = len - (len >> 3);
    for (size_t i = 0; i < split; i++) {
        uint32_t b = buf[i];
        crc = (crc >> 4) ^ CRC32_NIBBLE[(crc ^ b) & 0x0Fu];
        crc = (crc >> 4) ^ CRC32_NIBBLE[(crc ^ (b >> 4)) & 0x0Fu];
    }
    for (size_t i = split; i < len; i++) {
        crc ^= (uint32_t)buf[i];
        for (int bit = 0; bit < 8; bit++) {
            uint32_t mask = 0u - (crc & 1u);
            crc = (crc >> 1) ^ (0xEDB88320u & mask);
        }
    }
    return ~crc;
}

__attribute__((noinline))
static uint32_t adler32_mod65521(const uint8_t *buf, size_t len, uint32_t seed_adler) {
    uint32_t a = seed_adler & 0xFFFFu;
    uint32_t b = (seed_adler >> 16) & 0xFFFFu;
    for (size_t i = 0; i < len; i++) {
        a = (a + (uint32_t)buf[i]) % 65521u;
        b = (b + a) % 65521u;
    }
    return (b << 16) | a;
}

__attribute__((noinline))
static uint64_t run_bench(size_t active_len, int reps, uint32_t crc_init) {
    uint8_t *buf = (uint8_t *)malloc(BUF_LEN);
    if (!buf) return 0;

    uint32_t s = 0x9E3779B9u ^ crc_init;
    for (size_t i = 0; i < BUF_LEN; i++) {
        s ^= s << 13;
        s ^= s >> 17;
        s ^= s << 5;
        buf[i] = (uint8_t)(s & 0xFFu);
    }

    uint32_t crc_acc = crc_init;
    uint32_t adl_acc = 1u;
    for (int r = 0; r < reps; r++) {
        buf[(size_t)(r * 8191) & (active_len - 1u)] ^= (uint8_t)(adl_acc & 0xFFu);
        crc_acc = crc32_nibble_and_bitwise(buf, active_len, ~crc_acc);
        adl_acc = adler32_mod65521(buf, active_len, adl_acc ^ (crc_acc & 0x7FFFu));
    }

    free(buf);
    return ((uint64_t)crc_acc << 32) | (uint64_t)adl_acc;
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }

    size_t active_len = BUF_LEN;
    int reps = BASE_REPS;
    if (div > 1) {
        reps = BASE_REPS / div;
        if (reps < 1) {
            reps = 1;
            active_len = (size_t)BUF_LEN * (size_t)BASE_REPS / (size_t)div;
            active_len &= ~(size_t)63u;
            if (active_len < 4096u) active_len = 4096u;
        }
    }

    uint64_t csum = run_bench(active_len, reps, g_crc_init);
    g_sink = csum;

    const uint64_t expected_full = 0x26F32521D90774B4ULL;
    const uint64_t expected_quick = 0x5F98E1AA4DBB3023ULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL crc32_adler32: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL crc32_adler32(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH crc32_adler32 checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
