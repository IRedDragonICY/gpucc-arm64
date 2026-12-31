// 32-bit signed & unsigned constant division/modulo by non-powers-of-2:
// (3, 5, 6, 7, 9, 10, 11, 13, 25, 60, 100, 1000, 65535) vs runtime hardware idiv/div oracle.
#include <limits.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline)) static int32_t hw_sdiv(int32_t a, int32_t b) { return a / b; }
__attribute__((noinline)) static int32_t hw_smod(int32_t a, int32_t b) { return a % b; }
__attribute__((noinline)) static uint32_t hw_udiv(uint32_t a, uint32_t b) { return a / b; }
__attribute__((noinline)) static uint32_t hw_umod(uint32_t a, uint32_t b) { return a % b; }

#define CHECK_S32(X, D) do { \
    int32_t q_ = (X) / (D); \
    int32_t r_ = (X) % (D); \
    if (q_ != hw_sdiv((X), (D)) || r_ != hw_smod((X), (D))) return (D); \
    *cks = (*cks * 131ULL) ^ (uint64_t)(uint32_t)q_ ^ ((uint64_t)(uint32_t)r_ << 16); \
} while (0)

#define CHECK_U32(X, D) do { \
    uint32_t q_ = (X) / (uint32_t)(D); \
    uint32_t r_ = (X) % (uint32_t)(D); \
    if (q_ != hw_udiv((X), (uint32_t)(D)) || r_ != hw_umod((X), (uint32_t)(D))) return (D); \
    *cks = (*cks * 257ULL) ^ (uint64_t)q_ ^ ((uint64_t)r_ << 16); \
} while (0)

__attribute__((noinline))
static int test_s32_all(int32_t x, uint64_t *cks) {
    CHECK_S32(x, 3);  CHECK_S32(x, 5);  CHECK_S32(x, 6);  CHECK_S32(x, 7);
    CHECK_S32(x, 9);  CHECK_S32(x, 10); CHECK_S32(x, 11); CHECK_S32(x, 13);
    CHECK_S32(x, 25); CHECK_S32(x, 60); CHECK_S32(x, 100); CHECK_S32(x, 1000);
    CHECK_S32(x, 65535);
    return 0;
}

__attribute__((noinline))
static int test_u32_all(uint32_t x, uint64_t *cks) {
    CHECK_U32(x, 3);  CHECK_U32(x, 5);  CHECK_U32(x, 6);  CHECK_U32(x, 7);
    CHECK_U32(x, 9);  CHECK_U32(x, 10); CHECK_U32(x, 11); CHECK_U32(x, 13);
    CHECK_U32(x, 25); CHECK_U32(x, 60); CHECK_U32(x, 100); CHECK_U32(x, 1000);
    CHECK_U32(x, 65535);
    return 0;
}

int main(void) {
    static const int32_t svals[] = {
        0, 1, -1, 2, -2, 3, -3, 6, -6, 7, -7, 9, -9, 10, -10,
        99, -99, 100, -100, 999, -999, 1000, -1000, 65534, -65534, 65535, -65535, 65536, -65536,
        123456789, -123456789, INT32_MAX, INT32_MAX - 1, INT32_MIN + 1, INT32_MIN
    };
    static const uint32_t uvals[] = {
        0u, 1u, 2u, 3u, 5u, 7u, 9u, 10u, 24u, 25u, 26u, 59u, 60u, 61u,
        99u, 100u, 101u, 999u, 1000u, 65534u, 65535u, 65536u,
        0x7FFFFFFFu, 0x80000000u, 0x80000001u, 0xFFFFFFFEu, UINT32_MAX
    };

    int s = g_seed;
    uint64_t cks = 0x3232ULL;

    for (size_t i = 0; i < sizeof(svals) / sizeof(svals[0]); ++i) {
        int32_t v = svals[i] * s;
        int bad = test_s32_all(v, &cks);
        if (bad != 0) {
            printf("FAIL 02_const_div_mod_non_pow2_32 s32=%d div=%d\n", v, bad);
            return 1;
        }
    }
    for (size_t i = 0; i < sizeof(uvals) / sizeof(uvals[0]); ++i) {
        uint32_t v = uvals[i] * (uint32_t)s;
        int bad = test_u32_all(v, &cks);
        if (bad != 0) {
            printf("FAIL 02_const_div_mod_non_pow2_32 u32=%u div=%d\n", v, bad);
            return 2;
        }
    }

    printf("OK 02_const_div_mod_non_pow2_32 checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
