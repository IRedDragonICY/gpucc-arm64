// 64-bit signed & unsigned constant division/modulo by non-powers-of-2:
// (3, 5, 6, 7, 9, 10, 11, 13, 25, 60, 100, 1000, 65535) including INT64_MIN, INT64_MIN+1, UINT64_MAX.
// Tests 64-bit magic-multiplier add-overflow adjustment (e.g. unsigned div by 7!) against hardware idiv/div.
#include <limits.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline)) static int64_t hw_sdiv64(int64_t a, int64_t b) { return a / b; }
__attribute__((noinline)) static int64_t hw_smod64(int64_t a, int64_t b) { return a % b; }
__attribute__((noinline)) static uint64_t hw_udiv64(uint64_t a, uint64_t b) { return a / b; }
__attribute__((noinline)) static uint64_t hw_umod64(uint64_t a, uint64_t b) { return a % b; }

#define CHECK_S64(X, D) do { \
    int64_t q_ = (X) / (int64_t)(D); \
    int64_t r_ = (X) % (int64_t)(D); \
    if (q_ != hw_sdiv64((X), (int64_t)(D)) || r_ != hw_smod64((X), (int64_t)(D))) return (D); \
    *cks = (*cks * 131ULL) ^ (uint64_t)q_ ^ ((uint64_t)r_ << 7); \
} while (0)

#define CHECK_U64(X, D) do { \
    uint64_t q_ = (X) / (uint64_t)(D); \
    uint64_t r_ = (X) % (uint64_t)(D); \
    if (q_ != hw_udiv64((X), (uint64_t)(D)) || r_ != hw_umod64((X), (uint64_t)(D))) return (D); \
    *cks = (*cks * 257ULL) ^ q_ ^ (r_ << 7); \
} while (0)

__attribute__((noinline))
static int test_s64_all(int64_t x, uint64_t *cks) {
    CHECK_S64(x, 3);  CHECK_S64(x, 5);  CHECK_S64(x, 6);  CHECK_S64(x, 7);
    CHECK_S64(x, 9);  CHECK_S64(x, 10); CHECK_S64(x, 11); CHECK_S64(x, 13);
    CHECK_S64(x, 25); CHECK_S64(x, 60); CHECK_S64(x, 100); CHECK_S64(x, 1000);
    CHECK_S64(x, 65535);
    return 0;
}

__attribute__((noinline))
static int test_u64_all(uint64_t x, uint64_t *cks) {
    CHECK_U64(x, 3);  CHECK_U64(x, 5);  CHECK_U64(x, 6);  CHECK_U64(x, 7);
    CHECK_U64(x, 9);  CHECK_U64(x, 10); CHECK_U64(x, 11); CHECK_U64(x, 13);
    CHECK_U64(x, 25); CHECK_U64(x, 60); CHECK_U64(x, 100); CHECK_U64(x, 1000);
    CHECK_U64(x, 65535);
    return 0;
}

int main(void) {
    static const int64_t svals[] = {
        0LL, 1LL, -1LL, 2LL, -2LL, 7LL, -7LL, 10LL, -10LL, 65535LL, -65535LL,
        987654321012345LL, -987654321012345LL,
        INT64_MAX, INT64_MAX - 1LL, INT64_MIN + 1LL, INT64_MIN
    };
    static const uint64_t uvals[] = {
        0ULL, 1ULL, 2ULL, 6ULL, 7ULL, 8ULL, 9ULL, 10ULL, 65535ULL, 65536ULL,
        0x7FFFFFFFFFFFFFFFULL, 0x8000000000000000ULL, 0x8000000000000001ULL,
        0xFFFFFFFFFFFFFFFEULL, UINT64_MAX
    };

    int s = g_seed;
    uint64_t cks = 0x6464ULL;

    for (size_t i = 0; i < sizeof(svals) / sizeof(svals[0]); ++i) {
        int64_t v = svals[i] * (int64_t)s;
        int bad = test_s64_all(v, &cks);
        if (bad != 0) {
            printf("FAIL 03_const_div_mod_non_pow2_64 s64=%lld div=%d\n", (long long)v, bad);
            return 1;
        }
    }
    for (size_t i = 0; i < sizeof(uvals) / sizeof(uvals[0]); ++i) {
        uint64_t v = uvals[i] * (uint64_t)s;
        int bad = test_u64_all(v, &cks);
        if (bad != 0) {
            printf("FAIL 03_const_div_mod_non_pow2_64 u64=%llu div=%d\n", (unsigned long long)v, bad);
            return 2;
        }
    }

    printf("OK 03_const_div_mod_non_pow2_64 checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
