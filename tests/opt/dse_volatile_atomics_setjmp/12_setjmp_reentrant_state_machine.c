// Nested inner & outer `jmp_buf` exception handlers (`try_outer` -> `try_inner`)
// verifying stack frame & callee-saved register restoration across multi-level `longjmp`.
#include <setjmp.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static void maybe_throw(jmp_buf inner, jmp_buf outer, int mode) {
    if (mode == 1) {
        longjmp(inner, 11);
    } else if (mode == 2) {
        longjmp(outer, 22);
    }
}

__attribute__((noinline))
static int inner_handler(jmp_buf outer, int mode, int base) {
    jmp_buf inner;
    volatile int state = base * 3;
    int rc = setjmp(inner);
    if (rc == 0) {
        state = state + 5;
        maybe_throw(inner, outer, mode);
        return state + 100;
    }
    return state + rc * 10;
}

__attribute__((noinline))
static int outer_handler(int mode, int base) {
    jmp_buf outer;
    volatile int trace = base * 7;
    int rc = setjmp(outer);
    if (rc == 0) {
        trace = trace + 2;
        int r = inner_handler(outer, mode, base);
        return trace + r;
    }
    return trace + rc * 1000;
}

int main(void) {
    int s = g_seed;
    // mode 0: no throw -> trace = 7+2=9; inner state = 3+5=8 -> r = 108 -> 117
    int r0 = outer_handler(0, 1 * s);
    // mode 1: inner catches 11 -> trace = 14+2=16; inner state = 6+5=11 -> r = 11 + 110 = 121 -> 137
    int r1 = outer_handler(1, 2 * s);
    // mode 2: outer catches 22 -> trace = 21+2=23 -> 23 + 22000 = 22023
    int r2 = outer_handler(2, 3 * s);

    if (r0 != 117 || r1 != 137 || r2 != 22023) {
        printf("FAIL 12_setjmp_reentrant_state_machine r0=%d r1=%d r2=%d\n", r0, r1, r2);
        return 1;
    }

    uint64_t cks = (uint64_t)(uint32_t)r0 ^ ((uint64_t)(uint32_t)r1 << 12) ^ ((uint64_t)(uint32_t)r2 << 24);
    printf("OK 12_setjmp_reentrant_state_machine checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
