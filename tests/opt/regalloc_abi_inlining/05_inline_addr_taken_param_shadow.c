// Inlining address-taken by-value parameters & shadowed local variable/label names!
// Taking `&param` inside a `static inline` function and mutating `*p` MUST mutate ONLY the
// callee's parameter copy, NEVER the caller's argument variable, and shadowed local names (`x`, `tmp`, `i`)
// must not collide with caller locals!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static void bump_via_ptr(int *p, int delta) {
    *p += delta;
}

static inline int inline_mutate_param_copy(int x, int y) {
    int tmp = x * 2;
    int *px = &x;
    bump_via_ptr(px, 50); // mutates copy `x`, NOT caller's `x`!
    for (int i = 0; i < 3; ++i) {
        tmp += x + y + i;
    }
    return tmp;
}

static inline int inline_with_goto(int x) {
    int tmp = x + 1;
    if (tmp > 10) goto done_lbl;
    tmp *= 3;
done_lbl:
    return tmp;
}

__attribute__((noinline))
static int caller_with_same_names(int init) {
    int x = init;
    int y = init + 4;
    int tmp = 1000;
    int acc = 0;

    for (int i = 0; i < 5; ++i) {
        int r1 = inline_mutate_param_copy(x, y);
        int r2 = inline_with_goto(x + i * 4);
        acc += r1 + r2;
    }
    if (x != init || y != init + 4 || tmp != 1000) {
        return -999999; // caller locals were corrupted by inlining!
    }
    goto done_lbl;
done_lbl:
    return acc + tmp + x + y;
}

int main(void) {
    int init = 3 * g_seed;
    int got = caller_with_same_names(init);

    int exp_acc = 0;
    for (int i = 0; i < 5; ++i) {
        // x=3, y=7 -> tmp=6, x_copy=53 -> loop adds (53+7+0)+(53+7+1)+(53+7+2) = 183 -> r1 = 189
        int r1 = 189;
        int arg2 = 3 + i * 4;
        int t2 = arg2 + 1;
        int r2 = (t2 > 10) ? t2 : (t2 * 3);
        exp_acc += r1 + r2;
    }
    int exp = exp_acc + 1000 + 3 + 7;

    if (got != exp) {
        printf("FAIL 05_inline_addr_taken_param_shadow got=%d exp=%d\n", got, exp);
        return 1;
    }

    printf("OK 05_inline_addr_taken_param_shadow checksum=0x%016llx\n",
           (unsigned long long)(uint32_t)got);
    return 0;
}
