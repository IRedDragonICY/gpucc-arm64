// `setjmp` / `longjmp` inside a loop with nested call chains and `longjmp(env, 0) -> 1` semantics.
#include <setjmp.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static void level3_jump(jmp_buf env, int val) {
    // Note: C11 7.13.2.1p4: if val == 0, setjmp MUST return 1!
    longjmp(env, val);
}

__attribute__((noinline))
static int level2_work(jmp_buf env, int iter) {
    int sum = 0;
    for (int k = 0; k < 5; ++k) {
        sum += iter + k;
        if (k == 3 && (iter % 2) == 0) {
            // When iter == 0, passes val = 0 -> setjmp returns 1!
            level3_jump(env, iter * 10);
        }
    }
    return sum;
}

__attribute__((noinline))
static int64_t loop_with_setjmp(int trips) {
    volatile int64_t acc = 0;
    volatile int i = 0;

    while (i < trips) {
        jmp_buf env;
        int cur_i = i;
        int code = setjmp(env);
        if (code == 0) {
            int r = level2_work(env, cur_i);
            acc = acc + (int64_t)r;
        } else {
            acc = acc + (int64_t)(code * 100 + 7);
        }
        i = i + 1;
    }
    return acc;
}

int main(void) {
    int trips = 8 * g_seed;
    int64_t got = loop_with_setjmp(trips);

    int64_t exp = 0;
    for (int i = 0; i < 8; ++i) {
        if ((i % 2) == 0) {
            int code = (i == 0) ? 1 : (i * 10);
            exp += (int64_t)(code * 100 + 7);
        } else {
            int sum = 0;
            for (int k = 0; k < 5; ++k) sum += i + k;
            exp += sum;
        }
    }

    if (got != exp) {
        printf("FAIL 11_setjmp_nested_loop_longjmp got=%lld exp=%lld\n",
               (long long)got, (long long)exp);
        return 1;
    }

    printf("OK 11_setjmp_nested_loop_longjmp checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
