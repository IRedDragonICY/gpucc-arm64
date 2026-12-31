// Integer width promotion & truncation cascades across int8/uint8/int16/uint16/int32/uint32/int64/uint64.
// Catches missing `movsx`/`movzx`/32-bit high-half clearing after peephole or copy propagation!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t cascade_signed_narrow(uint64_t raw) {
    int8_t   s8  = (int8_t)(uint8_t)(raw & 0xFFu);
    uint16_t u16 = (uint16_t)(int16_t)s8;   // sign-extend 8 -> 16, then view as u16!
    int32_t  s32 = (int32_t)u16 - 40000;
    int16_t  s16 = (int16_t)(uint16_t)((uint32_t)s32 & 0xFFFFu);
    uint32_t u32 = (uint32_t)(int32_t)s16;  // sign-extend 16 -> 32, then zero-extend 32 -> 64!
    return (int64_t)(uint64_t)u32;
}

__attribute__((noinline))
static uint64_t clear_high32_after_u32_alu(uint64_t dirty64, uint32_t delta) {
    // Upper 32 bits of dirty64 are non-zero; 32-bit unsigned op MUST zero-extend to 64 bits!
    uint32_t lo = (uint32_t)dirty64;
    uint32_t sum = lo + delta;
    return (uint64_t)sum;
}

__attribute__((noinline))
static int64_t sign_extend_after_i32_alu(int64_t dirty64, uint32_t mask) {
    uint32_t u = (uint32_t)((uint64_t)dirty64 & 0xFFFFFFFFULL) | mask;
    int32_t  s = (int32_t)u;
    return (int64_t)s;
}

int main(void) {
    uint64_t s = (uint64_t)g_seed;

    // raw = 0x81 -> s8 = -127 -> u16 = 0xFF81 (65409) -> s32 = 25409 -> s16 = 25409 -> u32 = 25409
    int64_t c1 = cascade_signed_narrow(0xABCD123400000081ULL * s);
    if (c1 != 25409LL) {
        printf("FAIL 06_int_promotion_truncation_cascade c1=%lld\n", (long long)c1);
        return 1;
    }

    // raw = 0xFF -> s8 = -1 -> u16 = 65535 -> s32 = 25535 -> s16 = 25535
    // Wait: try raw = 0x05 -> s8 = 5 -> u16 = 5 -> s32 = -39995 (0xFFFF63C5) -> s16 = -39995 + 65536 = 25541?
    // Wait: -39995 & 0xFFFF = 25541 (0x63C5, positive int16!). Try raw = 0xFE -> s8 = -2 -> u16 = 65534 -> s32 = 25534.
    // Let's test raw = 0x7F -> s8 = 127 -> u16 = 127 -> s32 = -39873 (0xFFFF643F) -> s16 = 25663.
    // And raw where s16 is negative: raw = 0x80 -> s8 = -128 -> u16 = 65408 -> s32 = 25408.
    // What if u16 = 5000? Not from s8, so let's test raw = 0x7F too:
    int64_t c2 = cascade_signed_narrow(0x7FULL * s);
    if (c2 != 25663LL) {
        printf("FAIL 06_int_promotion_truncation_cascade c2=%lld\n", (long long)c2);
        return 2;
    }

    // Wrap 32-bit unsigned addition with dirty upper 32 bits:
    // lo = 0xFFFFFFFE, delta = 5 -> sum = 3 -> zero-extended uint64_t MUST be 3, NOT 0x7777777800000003!
    uint64_t z1 = clear_high32_after_u32_alu(0x77777777FFFFFFFEULL * s, 5u);
    if (z1 != 3ULL) {
        printf("FAIL 06_int_promotion_truncation_cascade z1=0x%016llx\n", (unsigned long long)z1);
        return 3;
    }

    int64_t sx1 = sign_extend_after_i32_alu(0x1234567800000005LL * (int64_t)s, 0x80000000u);
    if (sx1 != (int64_t)(int32_t)0x80000005u) {
        printf("FAIL 06_int_promotion_truncation_cascade sx1=0x%016llx\n", (unsigned long long)sx1);
        return 4;
    }

    uint64_t cks = (uint64_t)c1 ^ ((uint64_t)c2 << 12) ^ (z1 << 28) ^ (uint64_t)sx1;
    printf("OK 06_int_promotion_truncation_cascade checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
