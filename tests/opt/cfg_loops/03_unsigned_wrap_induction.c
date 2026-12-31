// Unsigned modular wrap-around induction variables (uint32_t, uint16_t, uint8_t).
// Catches unsound SCEV / trip-count assumptions treating unsigned IVs as non-wrapping!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint64_t wrap_u32_across_max(uint32_t start, uint32_t stop, uint32_t step, uint32_t *out_trips) {
    uint64_t acc = 0;
    uint32_t trips = 0;
    for (uint32_t x = start; x != stop; x += step) {
        acc = (acc * 131ULL) ^ (uint64_t)x;
        trips++;
        if (trips > 1000u) break;
    }
    *out_trips = trips;
    return acc;
}

__attribute__((noinline))
static uint32_t wrap_u8_full_cycle(uint8_t init, uint8_t odd_step) {
    uint32_t sum = 0;
    uint8_t cur = init;
    do {
        sum += (uint32_t)cur;
        cur = (uint8_t)(cur + odd_step);
    } while (cur != init);
    return sum;
}

__attribute__((noinline))
static uint64_t wrap_u16_stride(uint16_t start, uint16_t step, int count) {
    uint16_t v = start;
    uint64_t acc = 0;
    for (int i = 0; i < count; ++i) {
        v = (uint16_t)(v + step);
        acc += (uint64_t)v * (uint64_t)(i + 1);
    }
    return acc;
}

int main(void) {
    uint32_t s = (uint32_t)g_seed;
    uint32_t t1 = 0, t2 = 0;
    // Start near UINT32_MAX, wrap past 0 with step 1: 0xFFFFFFFA -> 0x00000006 (12 trips)
    uint64_t r1 = wrap_u32_across_max(0xFFFFFFFAu * s, 6u * s, 1u, &t1);
    if (t1 != 12u) {
        printf("FAIL 03_unsigned_wrap_induction r1 trips=%u\n", t1);
        return 1;
    }

    // Odd step mod 2^32: 17 * 29 = 493 -> wraps across 2^32 when starting at 0xFFFFFF00
    uint32_t st2 = 0xFFFFFF00u;
    uint32_t sp2 = st2 + 17u * 29u; // wraps past 0 -> 0x000000ED
    uint64_t r2 = wrap_u32_across_max(st2, sp2, 17u, &t2);
    if (t2 != 29u) {
        printf("FAIL 03_unsigned_wrap_induction r2 trips=%u\n", t2);
        return 2;
    }

    // Any odd step mod 256 visits every value 0..255 exactly once; sum(0..255) = 255*256/2 = 32640
    uint32_t cyc = wrap_u8_full_cycle((uint8_t)(42u * s), 37u);
    if (cyc != 32640u) {
        printf("FAIL 03_unsigned_wrap_induction u8 cycle sum=%u\n", cyc);
        return 3;
    }

    uint64_t r3 = wrap_u16_stride(65500u, 19u, 30);
    uint64_t cks = r1 ^ r2 ^ r3 ^ (uint64_t)cyc;
    printf("OK 03_unsigned_wrap_induction checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
