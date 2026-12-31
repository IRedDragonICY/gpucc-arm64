// Signed & unsigned division and modulo by powers of 2 (2, 4, 8, 16, 64, 1024)
// across negative and boundary dividends (catches naive `sar` without sign-bias towards zero!).
#include <limits.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline)) static int32_t ref_sdiv32(int32_t x, int32_t d) { return x / d; }
__attribute__((noinline)) static int32_t ref_smod32(int32_t x, int32_t d) { return x % d; }
__attribute__((noinline)) static int64_t ref_sdiv64(int64_t x, int64_t d) { return x / d; }
__attribute__((noinline)) static int64_t ref_smod64(int64_t x, int64_t d) { return x % d; }

__attribute__((noinline))
static int check_i32_pow2(int32_t x, uint64_t *cks) {
    int32_t q2 = x / 2,    r2 = x % 2;
    int32_t q4 = x / 4,    r4 = x % 4;
    int32_t q8 = x / 8,    r8 = x % 8;
    int32_t q16 = x / 16,  r16 = x % 16;
    int32_t q64 = x / 64,  r64 = x % 64;
    int32_t q1k = x / 1024, r1k = x % 1024;

    if (q2 != ref_sdiv32(x, 2) || r2 != ref_smod32(x, 2)) return 1;
    if (q4 != ref_sdiv32(x, 4) || r4 != ref_smod32(x, 4)) return 2;
    if (q8 != ref_sdiv32(x, 8) || r8 != ref_smod32(x, 8)) return 3;
    if (q16 != ref_sdiv32(x, 16) || r16 != ref_smod32(x, 16)) return 4;
    if (q64 != ref_sdiv32(x, 64) || r64 != ref_smod32(x, 64)) return 5;
    if (q1k != ref_sdiv32(x, 1024) || r1k != ref_smod32(x, 1024)) return 6;

    *cks = (*cks * 131ULL) ^ (uint64_t)(uint32_t)q2 ^ ((uint64_t)(uint32_t)r2 << 8)
         ^ (uint64_t)(uint32_t)q16 ^ ((uint64_t)(uint32_t)r64 << 16) ^ (uint64_t)(uint32_t)q1k
         ^ ((uint64_t)(uint32_t)r1k << 24);
    return 0;
}

__attribute__((noinline))
static int check_i64_pow2(int64_t x, uint64_t *cks) {
    int64_t q2 = x / 2LL,     r2 = x % 2LL;
    int64_t q4 = x / 4LL,     r4 = x % 4LL;
    int64_t q8 = x / 8LL,     r8 = x % 8LL;
    int64_t q16 = x / 16LL,   r16 = x % 16LL;
    int64_t q64 = x / 64LL,   r64 = x % 64LL;
    int64_t q1k = x / 1024LL, r1k = x % 1024LL;

    if (q2 != ref_sdiv64(x, 2) || r2 != ref_smod64(x, 2)) return 11;
    if (q4 != ref_sdiv64(x, 4) || r4 != ref_smod64(x, 4)) return 12;
    if (q8 != ref_sdiv64(x, 8) || r8 != ref_smod64(x, 8)) return 13;
    if (q16 != ref_sdiv64(x, 16) || r16 != ref_smod64(x, 16)) return 14;
    if (q64 != ref_sdiv64(x, 64) || r64 != ref_smod64(x, 64)) return 15;
    if (q1k != ref_sdiv64(x, 1024) || r1k != ref_smod64(x, 1024)) return 16;

    *cks = (*cks * 257ULL) ^ (uint64_t)q2 ^ (uint64_t)r8 ^ (uint64_t)q64 ^ (uint64_t)r1k;
    return 0;
}

__attribute__((noinline))
static uint64_t check_unsigned_pow2(uint32_t u32, uint64_t u64) {
    uint64_t h = (u32 / 2u) ^ (u32 % 2u) ^ (u32 / 16u) ^ (u32 % 64u) ^ (u32 / 1024u) ^ (u32 % 1024u);
    h ^= (u64 / 2ULL) ^ (u64 % 4ULL) ^ (u64 / 64ULL) ^ (u64 % 1024ULL) ^ (u64 / 1024ULL);
    return h;
}

int main(void) {
    static const int32_t vals32[] = {
        0, 1, 2, 7, 8, 9, 63, 64, 65, 1023, 1024, 1025,
        -1, -2, -3, -4, -7, -8, -9, -15, -16, -17,
        -63, -64, -65, -1023, -1024, -1025,
        INT32_MAX, INT32_MAX - 1, INT32_MIN + 1, INT32_MIN
    };
    static const int64_t vals64[] = {
        0LL, 1LL, -1LL, -2LL, -7LL, -8LL, -9LL, -15LL, -16LL, -17LL,
        -63LL, -64LL, -65LL, -1023LL, -1024LL, -1025LL,
        -4294967295LL, -4294967297LL,
        INT64_MAX, INT64_MIN + 1LL, INT64_MIN
    };

    int s = g_seed;
    uint64_t cks = 0x5D17ULL;

    for (size_t i = 0; i < sizeof(vals32) / sizeof(vals32[0]); ++i) {
        int32_t v = vals32[i] * s;
        int rc = check_i32_pow2(v, &cks);
        if (rc != 0) {
            printf("FAIL 01_sdiv_smod_pow2_negative i32=%d rc=%d\n", v, rc);
            return rc;
        }
        cks ^= check_unsigned_pow2((uint32_t)v, (uint64_t)(uint32_t)v * 0x100000003ULL);
    }

    for (size_t i = 0; i < sizeof(vals64) / sizeof(vals64[0]); ++i) {
        int64_t v = vals64[i] * (int64_t)s;
        int rc = check_i64_pow2(v, &cks);
        if (rc != 0) {
            printf("FAIL 01_sdiv_smod_pow2_negative i64=%lld rc=%d\n", (long long)v, rc);
            return rc;
        }
    }

    printf("OK 01_sdiv_smod_pow2_negative checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
