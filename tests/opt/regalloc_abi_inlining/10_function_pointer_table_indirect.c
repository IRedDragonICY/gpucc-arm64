// Indirect function-pointer table dispatch + devirtualization hazard (switching callback inside loop).
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

typedef int64_t (*bin_op_fn)(int64_t, int64_t);

static int64_t op_add(int64_t a, int64_t b) { return a + b; }
static int64_t op_sub(int64_t a, int64_t b) { return a - b; }
static int64_t op_mul(int64_t a, int64_t b) { return (a & 0xFFFFLL) * (b & 0xFFFFLL); }
static int64_t op_xor(int64_t a, int64_t b) { return (int64_t)((uint64_t)a ^ (uint64_t)b); }

struct Strategy {
    bin_op_fn fn;
    int64_t   bias;
};

__attribute__((noinline))
static int64_t run_dispatch(struct Strategy *st, const bin_op_fn *tbl, int n) {
    int64_t acc = 17;
    for (int i = 0; i < n; ++i) {
        acc = st->fn(acc, (int64_t)(i * 7 + 3)) + st->bias;
        // Dynamically mutate st->fn mid-loop so unsound devirtualization/LICM fails!
        st->fn = tbl[(i + 1) & 3];
        st->bias = (int64_t)((i & 3) - 1);
    }
    return acc;
}

int main(void) {
    static const bin_op_fn tbl[4] = {op_add, op_sub, op_mul, op_xor};
    struct Strategy st = {op_add, 5 * g_seed};

    int64_t got = run_dispatch(&st, tbl, 25);

    bin_op_fn cur_fn = op_add;
    int64_t cur_bias = 5;
    int64_t exp = 17;
    for (int i = 0; i < 25; ++i) {
        exp = cur_fn(exp, (int64_t)(i * 7 + 3)) + cur_bias;
        cur_fn = tbl[(i + 1) & 3];
        cur_bias = (int64_t)((i & 3) - 1);
    }

    if (got != exp) {
        printf("FAIL 10_function_pointer_table_indirect got=%lld exp=%lld\n",
               (long long)got, (long long)exp);
        return 1;
    }

    printf("OK 10_function_pointer_table_indirect checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
