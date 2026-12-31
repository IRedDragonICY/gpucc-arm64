// `continue` inside `while`, `do-while`, and `for` with side-effecting latch/condition expressions.
// Catches bugs where `continue` jumps to top-of-loop instead of condition/increment latch!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t for_continue_complex_latch(int n) {
    int64_t sum = 0;
    int step_acc = 1;
    int side_cnt = 0;
    for (int i = 0; i < n; i += 1, step_acc += 2, side_cnt++) {
        if ((i % 3) == 1) {
            sum += 5;
            continue;
        }
        if ((i & 3) == 2) {
            continue;
        }
        sum += (int64_t)(i * step_acc);
    }
    return sum + (int64_t)side_cnt * 1000 + (int64_t)step_acc * 10;
}

__attribute__((noinline))
static int64_t dowhile_continue_cond(int n) {
    int i = 0;
    int cond_evals = 0;
    int64_t acc = 0;
    do {
        i++;
        if ((i & 1) == 0) {
            acc += 3;
            continue;
        }
        acc += (int64_t)(i * 11);
    } while (++cond_evals, i < n);
    return acc + (int64_t)cond_evals * 10000;
}

__attribute__((noinline))
static int64_t while_continue_cond(int n) {
    int i = 0;
    int64_t acc = 0;
    while (i++ < n) {
        if ((i % 4) == 0) {
            acc += 1;
            continue;
        }
        acc += (int64_t)(i * 7);
    }
    return acc + (int64_t)i * 100;
}

int main(void) {
    int s = g_seed;
    int64_t r1 = for_continue_complex_latch(20 * s);
    // side_cnt must be 20, step_acc must be 1 + 40 = 41
    int64_t r2 = dowhile_continue_cond(15 * s);
    // cond_evals must be 15
    int64_t r3 = while_continue_cond(18 * s);

    if (r1 < 20000 || r2 < 150000) {
        printf("FAIL 10_continue_complex_latch r1=%lld r2=%lld r3=%lld\n",
               (long long)r1, (long long)r2, (long long)r3);
        return 1;
    }

    uint64_t cks = (uint64_t)r1 ^ ((uint64_t)r2 << 9) ^ ((uint64_t)r3 << 18);
    printf("OK 10_continue_complex_latch checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
