// OPT-PASS: sroa_small_struct
// OPT-FUNC: opt_sroa_pair
// OPT-TARGET-O2-IR-NOT: IR_LEA
// OPT-TARGET-O2-IR-NOT: IR_MOV_RM64
// OPT-TARGET-O2-IR-NOT: IR_MOV_MR64
// OPT-TARGET-O2-METRIC: ir_ops_lt_o0

// White-box target 12 (target -O2/-O3):
// Scalar Replacement of Aggregates (SROA) decomposes local `struct Pair { long x, y; }`
// into scalar virtual registers with zero stack-frame memory loads/stores or stack LEAs.
#include <stdint.h>
#include <stdio.h>

static volatile long g_seed = 1;

struct Pair {
    long x;
    long y;
};

__attribute__((noinline))
long opt_sroa_pair(long a, long b) {
    struct Pair p;
    p.x = a + 11L;
    p.y = b ^ 23L;
    p.x = p.x + p.y;
    return p.x - (p.y >> 1);
}

int main(void) {
    long s = g_seed;
    uint64_t cks = 0;
    for (long i = 0; i < 32; ++i) {
        long a = (i * 9 - 20) * s;
        long b = (i * 5 + 3) * s;
        long got = opt_sroa_pair(a, b);
        long px = (a + 11L) + (b ^ 23L);
        long py = (b ^ 23L);
        long exp = px - (py >> 1);
        if (got != exp) {
            printf("FAIL 12_sroa_small_struct i=%ld got=%ld exp=%ld\n", i, got, exp);
            return 1;
        }
        cks = cks * 131ULL + (uint64_t)got;
    }
    printf("OK 12_sroa_small_struct checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
