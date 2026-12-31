// Algebraic identities & De Morgan boolean simplifications (with side-effect preservation!).
// `x - x`, `x ^ x`, `x | 0`, `x & ~0`, `!!x`, `~(~x)`, `!(a && b)`, `!(a || b)`, `(x & m) | (x & ~m)`.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;
static int g_side_count = 0;

__attribute__((noinline))
static uint32_t side_val(uint32_t v) {
    g_side_count++;
    return v + (uint32_t)g_side_count;
}

__attribute__((noinline))
static uint64_t pure_identities(uint64_t x, uint64_t m) {
    uint64_t z1 = x - x;
    uint64_t z2 = x ^ x;
    uint64_t id1 = (x | 0ULL) & (~0ULL);
    uint64_t id2 = ~(~x);
    uint64_t id3 = (x + 0ULL) * 1ULL;
    uint64_t mux = (x & m) | (x & (~m)); // == x
    uint64_t xnor = ~((x ^ m)) ^ (~m);   // == x
    int b_norm = !!(x != 0ULL);
    return z1 + z2 + (id1 ^ id2) + id3 - mux + xnor + (uint64_t)b_norm;
}

__attribute__((noinline))
static int demorgan_check(int a, int b) {
    int lhs1 = !(a && b);
    int rhs1 = (!a) || (!b);
    int lhs2 = !(a || b);
    int rhs2 = (!a) && (!b);
    int lhs3 = !((a < b) && (b != 0));
    int rhs3 = (a >= b) || (b == 0);
    if (lhs1 != rhs1 || lhs2 != rhs2 || lhs3 != rhs3) return -1;
    return lhs1 + lhs2 * 2 + lhs3 * 4;
}

__attribute__((noinline))
static uint32_t side_effect_self_sub_trap(uint32_t base) {
    // CRITICAL: `side_val(base) - side_val(base)` MUST NOT fold to 0 because side_val has side effects!
    uint32_t a = side_val(base);
    uint32_t b = side_val(base);
    return b - a;
}

int main(void) {
    uint64_t s = (uint64_t)g_seed;
    static const uint64_t xs[] = {0ULL, 1ULL, 0x8000000000000000ULL, 0x123456789ABCDEF0ULL, ~0ULL};
    uint64_t cks = 0;

    for (size_t i = 0; i < sizeof(xs) / sizeof(xs[0]); ++i) {
        uint64_t x = xs[i] * s;
        uint64_t r = pure_identities(x, 0xF0F0F0F00F0F0F0FULL);
        uint64_t exp = x + (uint64_t)(x != 0ULL);
        if (r != exp) {
            printf("FAIL 11_algebraic_identities_demorgan i=%zu got=0x%llx exp=0x%llx\n",
                   i, (unsigned long long)r, (unsigned long long)exp);
            return 1;
        }
        cks = cks * 131ULL + r;
    }

    for (int a = -2; a <= 2; ++a) {
        for (int b = -2; b <= 2; ++b) {
            int dm = demorgan_check(a * (int)s, b);
            if (dm < 0) {
                printf("FAIL 11_algebraic_identities_demorgan demorgan a=%d b=%d\n", a, b);
                return 2;
            }
            cks = cks * 33ULL + (uint64_t)dm;
        }
    }

    g_side_count = 0;
    uint32_t diff = side_effect_self_sub_trap(10u * (uint32_t)s);
    if (diff != 1u || g_side_count != 2) {
        printf("FAIL 11_algebraic_identities_demorgan side effect diff=%u cnt=%d\n",
               diff, g_side_count);
        return 3;
    }

    cks ^= (uint64_t)diff << 40;
    printf("OK 11_algebraic_identities_demorgan checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
