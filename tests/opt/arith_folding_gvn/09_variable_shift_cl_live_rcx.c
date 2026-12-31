// Variable shifts requiring `%cl` (`%rcx`) while `%rcx` (System V 4th GP parameter!)
// and multiple other GP temporaries are simultaneously live!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint64_t cl_hazard_6args(uint64_t a_rdi, uint64_t b_rsi, uint64_t c_rdx,
                                uint64_t d_rcx, uint64_t e_r8,  uint64_t f_r9) {
    // Note: d_rcx arrives in %rcx! Shifting by (b_rsi & 31) and (e_r8 & 31) MUST preserve d_rcx!
    unsigned s1 = (unsigned)(b_rsi & 31ULL);
    unsigned s2 = (unsigned)(e_r8 & 31ULL);
    unsigned s3 = (unsigned)(d_rcx & 31ULL);

    uint64_t t1 = (a_rdi << s1) + d_rcx;
    uint64_t t2 = (c_rdx >> s2) ^ d_rcx;
    int64_t  t3 = ((int64_t)f_r9) >> s3;
    uint64_t t4 = (d_rcx << ((s1 + 3u) & 31u)) - b_rsi;
    return t1 ^ t2 ^ (uint64_t)t3 ^ t4 ^ (d_rcx * 17ULL);
}

__attribute__((noinline))
static uint32_t cl_nested_shift_expr(uint32_t x, uint32_t y, uint32_t z, uint32_t w) {
    // Both LHS and RHS of binary operator contain variable shifts!
    uint32_t lhs = (x << (y & 15u)) + (z >> (w & 15u));
    uint32_t rhs = (w << (x & 15u)) ^ (y >> (z & 15u));
    return (lhs >> ((rhs & 7u) + 1u)) + rhs + w;
}

int main(void) {
    uint64_t s = (uint64_t)g_seed;
    uint64_t a = 0x123456789ABCDEF0ULL * s;
    uint64_t b = 13ULL * s;
    uint64_t c = 0xFEDCBA9876543210ULL * s;
    uint64_t d = 0xCAFEBABE00000007ULL * s;
    uint64_t e = 19ULL * s;
    uint64_t f = (uint64_t)(-9876543210123LL * (int64_t)s);

    uint64_t got = cl_hazard_6args(a, b, c, d, e, f);

    uint64_t exp_t1 = (a << 13) + d;
    uint64_t exp_t2 = (c >> 19) ^ d;
    int64_t  exp_t3 = ((int64_t)f) >> 7;
    uint64_t exp_t4 = (d << 16) - b;
    uint64_t exp = exp_t1 ^ exp_t2 ^ (uint64_t)exp_t3 ^ exp_t4 ^ (d * 17ULL);

    if (got != exp) {
        printf("FAIL 09_variable_shift_cl_live_rcx got=0x%llx exp=0x%llx\n",
               (unsigned long long)got, (unsigned long long)exp);
        return 1;
    }

    uint64_t cks = got;
    for (uint32_t i = 1; i <= 20; ++i) {
        uint32_t r = cl_nested_shift_expr(0x13579BDFu + i, i * 3u, 0x2468ACE0u ^ i, i * 7u + 5u);
        cks = cks * 131ULL + (uint64_t)r;
    }

    printf("OK 09_variable_shift_cl_live_rcx checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
