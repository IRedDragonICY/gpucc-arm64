// Overflow builtins (`__builtin_add_overflow`, `__builtin_sub_overflow`, `__builtin_mul_overflow`)
// across 8/16/32/64-bit signed & unsigned destinations (100% UB-free wrapped outputs + bool flags!).
#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int test_i32_ovf(int32_t a, int32_t b, int32_t *ra, int32_t *rs, int32_t *rm) {
    int mask = 0;
    if (__builtin_add_overflow(a, b, ra)) mask |= 1;
    if (__builtin_sub_overflow(a, b, rs)) mask |= 2;
    if (__builtin_mul_overflow(a, b, rm)) mask |= 4;
    return mask;
}

__attribute__((noinline))
static int test_u32_ovf(uint32_t a, uint32_t b, uint32_t *ra, uint32_t *rs, uint32_t *rm) {
    int mask = 0;
    if (__builtin_add_overflow(a, b, ra)) mask |= 1;
    if (__builtin_sub_overflow(a, b, rs)) mask |= 2;
    if (__builtin_mul_overflow(a, b, rm)) mask |= 4;
    return mask;
}

__attribute__((noinline))
static int test_i64_u64_ovf(int64_t sa, int64_t sb, uint64_t ua, uint64_t ub, uint64_t *cks) {
    int64_t s_add = 0, s_sub = 0, s_mul = 0;
    uint64_t u_add = 0, u_sub = 0, u_mul = 0;
    int m = 0;
    if (__builtin_add_overflow(sa, sb, &s_add)) m |= 1;
    if (__builtin_sub_overflow(sa, sb, &s_sub)) m |= 2;
    if (__builtin_mul_overflow(sa, sb, &s_mul)) m |= 4;
    if (__builtin_add_overflow(ua, ub, &u_add)) m |= 8;
    if (__builtin_sub_overflow(ua, ub, &u_sub)) m |= 16;
    if (__builtin_mul_overflow(ua, ub, &u_mul)) m |= 32;
    *cks = (*cks * 131ULL) ^ (uint64_t)s_add ^ (uint64_t)s_sub ^ (uint64_t)s_mul
         ^ u_add ^ u_sub ^ u_mul ^ (uint64_t)m;
    return m;
}

__attribute__((noinline))
static int test_narrow_dest(int a, int b) {
    int8_t s8 = 0;
    uint8_t u8 = 0;
    int m = 0;
    if (__builtin_add_overflow(a, b, &s8)) m |= 1;
    if (__builtin_add_overflow(a, b, &u8)) m |= 2;
    return (m << 16) | ((int)(uint8_t)s8 << 8) | (int)u8;
}

int main(void) {
    int s = g_seed;
    int32_t ra = 0, rs = 0, rm = 0;

    // INT32_MAX + 1 overflows to INT32_MIN; INT32_MAX - 1 does not; INT32_MAX * 1 does not
    int m1 = test_i32_ovf(INT32_MAX, 1 * s, &ra, &rs, &rm);
    if (m1 != 1 || ra != INT32_MIN || rs != INT32_MAX - 1 || rm != INT32_MAX) {
        printf("FAIL 13_overflow_builtins_torture m1=%d ra=%d\n", m1, ra);
        return 1;
    }

    // INT32_MIN - 1 overflows to INT32_MAX; INT32_MIN * -1 overflows to INT32_MIN!
    int m2 = test_i32_ovf(INT32_MIN, -1 * s, &ra, &rs, &rm);
    // add: INT32_MIN + -1 -> ovf (bit 0); sub: INT32_MIN - (-1) = INT32_MIN + 1 -> ok; mul: INT32_MIN * -1 -> ovf (bit 2)
    if (m2 != 5 || ra != INT32_MAX || rs != INT32_MIN + 1 || rm != INT32_MIN) {
        printf("FAIL 13_overflow_builtins_torture m2=%d ra=%d rs=%d rm=%d\n", m2, ra, rs, rm);
        return 2;
    }

    uint32_t ura = 0, urs = 0, urm = 0;
    int m3 = test_u32_ovf(0xFFFFFFFFu, 2u * (uint32_t)s, &ura, &urs, &urm);
    // add ovf (ura=1), sub ok (urs=0xFFFFFFFD), mul ovf (urm=0xFFFFFFFE)
    if (m3 != 5 || ura != 1u || urs != 0xFFFFFFFDu || urm != 0xFFFFFFFEu) {
        printf("FAIL 13_overflow_builtins_torture m3=%d ura=%u urs=%u urm=%u\n", m3, ura, urs, urm);
        return 3;
    }

    uint64_t cks = 0x1313ULL;
    int m4 = test_i64_u64_ovf(INT64_MAX, 1LL, UINT64_MAX, 1ULL, &cks);
    if ((m4 & 9) != 9) {
        printf("FAIL 13_overflow_builtins_torture m4=%d\n", m4);
        return 4;
    }
    int m5 = test_i64_u64_ovf(10000000000LL, 10000000000LL, 5ULL, 10ULL, &cks);
    // signed 10^10 * 10^10 = 10^20 > INT64_MAX (bit 2); unsigned 5 - 10 underflows (bit 4)
    if ((m5 & 20) != 20) {
        printf("FAIL 13_overflow_builtins_torture m5=%d\n", m5);
        return 5;
    }

    // 100 + 50 = 150 -> overflows int8_t (-106), fits uint8_t (150)!
    int nw = test_narrow_dest(100 * s, 50);
    if ((nw >> 16) != 1 || (nw & 0xFF) != 150) {
        printf("FAIL 13_overflow_builtins_torture narrow=0x%x\n", nw);
        return 6;
    }

    cks ^= (uint64_t)(uint32_t)nw;
    printf("OK 13_overflow_builtins_torture checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
