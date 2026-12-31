// Nested union active-member switches inside loops (SROA & TBAA hazard).
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

struct Variant {
    int kind;
    union {
        struct {
            int32_t lo;
            int32_t hi;
        } pair;
        union {
            uint64_t word;
            uint16_t lanes[4];
        } bits;
        double fp;
    } payload;
};

__attribute__((noinline))
static uint64_t process_variants(int n, int seed) {
    struct Variant v;
    v.kind = 0;
    v.payload.bits.word = 0;
    uint64_t acc = 0xA5A55A5AULL;

    for (int i = 0; i < n; ++i) {
        int mode = (i + seed) % 3;
        v.kind = mode;
        if (mode == 0) {
            v.payload.pair.lo = i * 17 - 50;
            v.payload.pair.hi = i * 31 + 19;
            acc ^= (uint64_t)(uint32_t)v.payload.pair.lo + ((uint64_t)(uint32_t)v.payload.pair.hi << 20);
        } else if (mode == 1) {
            v.payload.bits.word = 0x0102030405060708ULL + (uint64_t)i * 0x100010001ULL;
            v.payload.bits.lanes[1] ^= (uint16_t)(0xBEEFu + (unsigned)i);
            acc += v.payload.bits.word ^ (uint64_t)v.payload.bits.lanes[3];
        } else {
            v.payload.fp = (double)(i + 1) * 1.5;
            long trunc = (long)(v.payload.fp * 4.0);
            acc = (acc << 3) ^ (acc >> 11) ^ (uint64_t)trunc;
        }
    }
    return acc;
}

int main(void) {
    int s = g_seed;
    uint64_t r1 = process_variants(45, s);
    uint64_t r2 = process_variants(12, s + 2);
    if (r1 == r2 || r1 == 0) {
        printf("FAIL 04_nested_union_active_member r1=%llu r2=%llu\n",
               (unsigned long long)r1, (unsigned long long)r2);
        return 1;
    }
    uint64_t cks = r1 ^ (r2 * 0x9E3779B185EBCA87ULL);
    printf("OK 04_nested_union_active_member checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
