// Signed & unsigned bitfield sign-extension and zero-extension edge cases:
// Note: A 1-bit signed bitfield (`int flag : 1;`) has values `0` and `-1` (NEVER `+1`)!
// Also tests 5-bit, 17-bit, and 37-bit signed/unsigned bitfields combined with ALU folding.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

struct BitExt {
    signed int   s1  : 1;
    unsigned int u1  : 1;
    signed int   s5  : 5;
    unsigned int u5  : 5;
    signed int   s17 : 17;
    uint64_t     u37 : 37;
    int64_t      s37 : 37;
};

__attribute__((noinline))
static int64_t eval_bitfields(const struct BitExt *b) {
    // Each extraction must properly sign- or zero-extend before arithmetic!
    int64_t a = (int64_t)b->s1 * 100;
    int64_t c = (int64_t)b->u1 * 100;
    int64_t d = (int64_t)(b->s5 / 2);
    int64_t e = (int64_t)(b->u5 / 2u);
    int64_t f = (int64_t)b->s17 + (int64_t)b->u37 + b->s37;
    return a + c + d + e + f;
}

int main(void) {
    int s = g_seed;
    struct BitExt b;
    b.s1 = -1 * s; // 1-bit signed: -1
    b.u1 = 1u * (unsigned)s;
    b.s5 = -15 * s;
    b.u5 = 31u;
    b.s17 = -65500 * s;
    b.u37 = (1ULL << 36) + 12345ULL;
    b.s37 = -((1LL << 35) + 999LL);

    if (b.s1 != -1 || b.u1 != 1u) {
        printf("FAIL 16_bitfield_sign_zero_extract_fold 1-bit s1=%d u1=%u\n", b.s1, b.u1);
        return 1;
    }

    int64_t got = eval_bitfields(&b);
    // a = -100, c = +100 -> a+c = 0
    // d = -15 / 2 = -7, e = 31 / 2 = 15 -> d+e = 8
    // f = -65500 + 68719489081 - 34359739367 = 34359684214
    int64_t exp = 8LL + (-65500LL) + ((1LL << 36) + 12345LL) - ((1LL << 35) + 999LL);
    if (got != exp) {
        printf("FAIL 16_bitfield_sign_zero_extract_fold got=%lld exp=%lld\n",
               (long long)got, (long long)exp);
        return 2;
    }

    printf("OK 16_bitfield_sign_zero_extract_fold checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
