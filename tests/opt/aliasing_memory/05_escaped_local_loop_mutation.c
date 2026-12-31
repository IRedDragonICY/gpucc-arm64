// Address-escaped local variable mutated through saved global pointer inside a loop.
// Defeats unsound mem2reg / scalar register promotion / LICM hoisting of local `x`.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;
static int *g_escaped_ptr = NULL;

__attribute__((noinline))
static void escape_addr(int *p) {
    g_escaped_ptr = p;
}

__attribute__((noinline))
static void side_effect_step(int iter) {
    if (g_escaped_ptr != NULL) {
        *g_escaped_ptr += (iter & 3) + 2;
    }
}

__attribute__((noinline))
static int run_escaped_loop(int init_val, int n) {
    int x = init_val;
    int sum = 0;
    escape_addr(&x);
    for (int i = 0; i < n; ++i) {
        side_effect_step(i);
        // x WAS mutated by side_effect_step(i) via g_escaped_ptr!
        sum += x * (i + 1);
        if ((i & 1) == 1) {
            x -= 1;
        }
    }
    g_escaped_ptr = NULL;
    return sum + x * 100;
}

int main(void) {
    int init = 5 * g_seed;
    int got = run_escaped_loop(init, 10);

    // Reference simulation without escaped pointer
    int ref_x = init;
    int ref_sum = 0;
    for (int i = 0; i < 10; ++i) {
        ref_x += (i & 3) + 2;
        ref_sum += ref_x * (i + 1);
        if ((i & 1) == 1) ref_x -= 1;
    }
    int exp = ref_sum + ref_x * 100;

    if (got != exp) {
        printf("FAIL 05_escaped_local_loop_mutation got=%d exp=%d\n", got, exp);
        return 1;
    }

    printf("OK 05_escaped_local_loop_mutation checksum=0x%016llx\n",
           (unsigned long long)(uint32_t)got);
    return 0;
}
