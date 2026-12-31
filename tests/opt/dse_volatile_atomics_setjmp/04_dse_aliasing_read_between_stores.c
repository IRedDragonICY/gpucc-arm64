// Dead Store Elimination (DSE) aliasing read-between-stores trap:
// `*p = 10; int r = *q; *p = 20;` — `*p = 10` is NOT dead when `q` may alias `p`!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int dse_may_alias_read_between(int *p, const int *q, int v1, int v2) {
    *p = v1;
    int observed = *q;
    *p = v2;
    return observed;
}

__attribute__((noinline))
static int64_t dse_indirect_call_between(int64_t *p, int64_t (*reader)(const int64_t *),
                                         const int64_t *arg) {
    *p = 1234567LL;
    int64_t seen = reader(arg);
    *p = 7654321LL;
    return seen;
}

__attribute__((noinline))
static int64_t read_i64_helper(const int64_t *x) {
    return *x * 3LL;
}

int main(void) {
    int s = g_seed;
    int x = 0, y = 99 * s;

    // 1. Aliased: p == q == &x -> observed MUST be 10, final x MUST be 20!
    int r_same = dse_may_alias_read_between(&x, &x, 10 * s, 20 * s);
    if (r_same != 10 || x != 20) {
        printf("FAIL 04_dse_aliasing_read_between_stores same r=%d x=%d\n", r_same, x);
        return 1;
    }

    // 2. Disjoint: p == &x, q == &y -> observed MUST be 99, final x MUST be 40!
    int r_diff = dse_may_alias_read_between(&x, &y, 30 * s, 40 * s);
    if (r_diff != 99 || x != 40) {
        printf("FAIL 04_dse_aliasing_read_between_stores diff r=%d x=%d\n", r_diff, x);
        return 2;
    }

    // 3. Call between stores reading aliased pointer
    int64_t cell = -1;
    int64_t seen = dse_indirect_call_between(&cell, read_i64_helper, &cell);
    if (seen != 1234567LL * 3LL || cell != 7654321LL) {
        printf("FAIL 04_dse_aliasing_read_between_stores call seen=%lld cell=%lld\n",
               (long long)seen, (long long)cell);
        return 3;
    }

    uint64_t cks = (uint64_t)(uint32_t)r_same ^ ((uint64_t)(uint32_t)r_diff << 12) ^ (uint64_t)seen;
    printf("OK 04_dse_aliasing_read_between_stores checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
