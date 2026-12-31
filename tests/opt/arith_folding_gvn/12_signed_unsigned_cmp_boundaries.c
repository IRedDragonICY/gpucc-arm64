// Signed vs unsigned relational comparisons (<, <=, >, >=, ==, !=) & branch condition inversions
// at boundary values (0, 1, -1, INT32_MIN, INT32_MAX, UINT32_MAX, INT64_MIN, INT64_MAX, UINT64_MAX).
// Catches signed/unsigned CC mixups (CC_L vs CC_B, CC_LE vs CC_BE, CC_G vs CC_A, CC_GE vs CC_AE)!
#include <limits.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint32_t cmp_pack_s32(int32_t a, int32_t b) {
    uint32_t m = 0;
    if (a <  b) m |= 1u << 0;
    if (a <= b) m |= 1u << 1;
    if (a >  b) m |= 1u << 2;
    if (a >= b) m |= 1u << 3;
    if (a == b) m |= 1u << 4;
    if (a != b) m |= 1u << 5;
    if (!(a <  b)) m |= 1u << 6;
    if (!(a <= b)) m |= 1u << 7;
    return m;
}

__attribute__((noinline))
static uint32_t cmp_pack_u32(uint32_t a, uint32_t b) {
    uint32_t m = 0;
    if (a <  b) m |= 1u << 0;
    if (a <= b) m |= 1u << 1;
    if (a >  b) m |= 1u << 2;
    if (a >= b) m |= 1u << 3;
    if (a == b) m |= 1u << 4;
    if (a != b) m |= 1u << 5;
    if (!(a >  b)) m |= 1u << 6;
    if (!(a >= b)) m |= 1u << 7;
    return m;
}

__attribute__((noinline))
static uint32_t cmp_pack_s64_u64(int64_t sa, int64_t sb, uint64_t ua, uint64_t ub) {
    uint32_t m = 0;
    m |= (uint32_t)(sa < sb)  << 0;
    m |= (uint32_t)(sa <= sb) << 1;
    m |= (uint32_t)(sa > sb)  << 2;
    m |= (uint32_t)(sa >= sb) << 3;
    m |= (uint32_t)(ua < ub)  << 4;
    m |= (uint32_t)(ua <= ub) << 5;
    m |= (uint32_t)(ua > ub)  << 6;
    m |= (uint32_t)(ua >= ub) << 7;
    return m;
}

int main(void) {
    static const uint32_t b32[] = {
        0u, 1u, 2u, 0x7FFFFFFEu, 0x7FFFFFFFu, 0x80000000u, 0x80000001u, 0xFFFFFFFEu, 0xFFFFFFFFu
    };
    static const uint64_t b64[] = {
        0ULL, 1ULL, 0x7FFFFFFFFFFFFFFFULL, 0x8000000000000000ULL,
        0x8000000000000001ULL, 0xFFFFFFFFFFFFFFFEULL, 0xFFFFFFFFFFFFFFFFULL
    };

    uint32_t s = (uint32_t)g_seed;
    // Key sanity check: signed -1 < 0, whereas unsigned 0xFFFFFFFFu > 0u!
    uint32_t ms = cmp_pack_s32((int32_t)(0xFFFFFFFFu * s), 0);
    uint32_t mu = cmp_pack_u32(0xFFFFFFFFu * s, 0u);
    if ((ms & 1u) != 1u || (mu & 1u) != 0u || (mu & 4u) != 4u) {
        printf("FAIL 12_signed_unsigned_cmp_boundaries -1 vs 0: ms=0x%x mu=0x%x\n", ms, mu);
        return 1;
    }

    uint64_t cks = 0;
    size_t n32 = sizeof(b32) / sizeof(b32[0]);
    for (size_t i = 0; i < n32; ++i) {
        for (size_t j = 0; j < n32; ++j) {
            uint32_t va = b32[i] * s;
            uint32_t vb = b32[j] * s;
            uint32_t ps = cmp_pack_s32((int32_t)va, (int32_t)vb);
            uint32_t pu = cmp_pack_u32(va, vb);
            // Verify complement invariants: (a < b) ^ !(a < b) == 1
            if ((((ps >> 0) ^ (ps >> 6)) & 1u) != 1u || (((pu >> 2) ^ (pu >> 6)) & 1u) != 1u) {
                printf("FAIL 12_signed_unsigned_cmp_boundaries complement i=%zu j=%zu\n", i, j);
                return 2;
            }
            cks = cks * 131ULL + (uint64_t)ps + ((uint64_t)pu << 8);
        }
    }

    size_t n64 = sizeof(b64) / sizeof(b64[0]);
    for (size_t i = 0; i < n64; ++i) {
        for (size_t j = 0; j < n64; ++j) {
            uint64_t va = b64[i] * (uint64_t)s;
            uint64_t vb = b64[j] * (uint64_t)s;
            uint32_t p64 = cmp_pack_s64_u64((int64_t)va, (int64_t)vb, va, vb);
            cks = cks * 257ULL + (uint64_t)p64;
        }
    }

    printf("OK 12_signed_unsigned_cmp_boundaries checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
