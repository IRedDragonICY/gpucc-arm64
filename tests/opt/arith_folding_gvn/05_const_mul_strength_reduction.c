// Constant multiplication strength reduction (* 0, * 1, * -1, * 2, * 3, * 5, * 7, * 8,
// * 9, * 15, * 17, * 24, * 31, * 63, * 100, * -7, * -9) vs runtime `imul` oracle.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline)) static int64_t hw_mul_i64(int64_t x, int64_t k) { return x * k; }
__attribute__((noinline)) static uint64_t hw_mul_u64(uint64_t x, uint64_t k) { return x * k; }

#define CHK_M64(X, K) do { \
    int64_t g_ = (X) * (int64_t)(K); \
    int64_t e_ = hw_mul_i64((X), (int64_t)(K)); \
    if (g_ != e_) return 1; \
    *cks = (*cks * 131ULL) ^ (uint64_t)g_; \
} while (0)

#define CHK_MU64(X, K) do { \
    uint64_t g_ = (X) * (uint64_t)(K); \
    uint64_t e_ = hw_mul_u64((X), (uint64_t)(K)); \
    if (g_ != e_) return 2; \
    *cks = (*cks * 257ULL) ^ g_; \
} while (0)

__attribute__((noinline))
static int test_mul_i64(int64_t x, uint64_t *cks) {
    CHK_M64(x, 0);   CHK_M64(x, 1);   CHK_M64(x, -1);  CHK_M64(x, 2);
    CHK_M64(x, 3);   CHK_M64(x, 5);   CHK_M64(x, 7);   CHK_M64(x, 8);
    CHK_M64(x, 9);   CHK_M64(x, 15);  CHK_M64(x, 17);  CHK_M64(x, 24);
    CHK_M64(x, 31);  CHK_M64(x, 63);  CHK_M64(x, 100); CHK_M64(x, -7);
    CHK_M64(x, -9);
    return 0;
}

__attribute__((noinline))
static int test_mul_u64(uint64_t x, uint64_t *cks) {
    CHK_MU64(x, 0);  CHK_MU64(x, 1);  CHK_MU64(x, 2);  CHK_MU64(x, 3);
    CHK_MU64(x, 5);  CHK_MU64(x, 7);  CHK_MU64(x, 8);  CHK_MU64(x, 9);
    CHK_MU64(x, 15); CHK_MU64(x, 17); CHK_MU64(x, 24); CHK_MU64(x, 31);
    CHK_MU64(x, 63); CHK_MU64(x, 100);
    return 0;
}

int main(void) {
    static const int64_t svals[] = {
        0LL, 1LL, -1LL, 2LL, -2LL, 37LL, -37LL, 1000003LL, -1000003LL,
        (1LL << 40) + 19LL, -((1LL << 40) + 19LL)
    };
    static const uint64_t uvals[] = {
        0ULL, 1ULL, 7ULL, 255ULL, 0x123456789ABCDEF0ULL, 0xFFFFFFFFFFFFFFFFULL
    };

    int s = g_seed;
    uint64_t cks = 0x55AAULL;

    for (size_t i = 0; i < sizeof(svals) / sizeof(svals[0]); ++i) {
        if (test_mul_i64(svals[i] * (int64_t)s, &cks) != 0) {
            printf("FAIL 05_const_mul_strength_reduction i64 idx=%zu\n", i);
            return 1;
        }
    }
    for (size_t i = 0; i < sizeof(uvals) / sizeof(uvals[0]); ++i) {
        if (test_mul_u64(uvals[i] * (uint64_t)s, &cks) != 0) {
            printf("FAIL 05_const_mul_strength_reduction u64 idx=%zu\n", i);
            return 2;
        }
    }

    printf("OK 05_const_mul_strength_reduction checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
