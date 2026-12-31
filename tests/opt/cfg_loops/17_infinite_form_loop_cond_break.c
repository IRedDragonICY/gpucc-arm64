// Infinite-form `for (;;)` loops with nested inner loops, state resets, and outer `goto` exits.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint64_t run_collatz_like_machine(uint32_t init, int max_epochs) {
    uint64_t acc = 0;
    uint32_t cur = init;
    int epoch = 0;

    for (;;) {
        if (epoch >= max_epochs) {
            break;
        }
        epoch++;

        int inner_steps = 0;
        for (;;) {
            acc ^= (uint64_t)cur + ((uint64_t)epoch << 12) + (uint64_t)inner_steps;
            if (cur <= 1u) {
                cur = (uint32_t)(epoch * 19 + 7);
                break;
            }
            if (inner_steps >= 12) {
                if ((cur & 7u) == 5u) {
                    goto early_terminate;
                }
                break;
            }
            if ((cur & 1u) == 0u) {
                cur >>= 1;
            } else {
                cur = cur * 3u + 1u;
            }
            inner_steps++;
        }
    }
    return acc ^ 0x11110000ULL;

early_terminate:
    return acc ^ ((uint64_t)cur << 32) ^ 0x22220000ULL;
}

int main(void) {
    uint32_t s = (uint32_t)g_seed;
    uint64_t r1 = run_collatz_like_machine(27u * s, 15);
    uint64_t r2 = run_collatz_like_machine(12u * s, 10);
    if (r1 == 0 || r2 == 0 || r1 == r2) {
        printf("FAIL 17_infinite_form_loop_cond_break r1=0x%llx r2=0x%llx\n",
               (unsigned long long)r1, (unsigned long long)r2);
        return 1;
    }

    uint64_t cks = r1 ^ (r2 * 1099511628211ULL);
    printf("OK 17_infinite_form_loop_cond_break checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
