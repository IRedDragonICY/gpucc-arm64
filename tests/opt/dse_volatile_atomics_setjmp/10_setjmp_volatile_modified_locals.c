// C11 7.13.2.1 compliant `setjmp` / `longjmp` local variable preservation:
// 1. `volatile` locals modified AFTER `setjmp` MUST retain their post-`setjmp` modified values!
// 2. Non-volatile locals initialized BEFORE `setjmp` and NOT modified after `setjmp` MUST retain
//    their values (even under high register pressure in callee functions!).
#include <setjmp.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t clobber_regs_and_jump(jmp_buf env, int code, int depth) {
    if (depth <= 0) {
        return 0;
    }
    // Pressure RBX, R12, R13, R14, R15 in callee before longjmp!
    int64_t r0 = 0x11111111LL * depth;
    int64_t r1 = 0x22222222LL * depth;
    int64_t r2 = 0x33333333LL * depth;
    int64_t r3 = 0x44444444LL * depth;
    int64_t r4 = 0x55555555LL * depth;
    for (int i = 0; i < 6; ++i) {
        r0 += r1 ^ i;
        r1 += r2 ^ (i * 3);
        r2 += r3 ^ (i * 5);
        r3 += r4 ^ (i * 7);
        r4 += r0 ^ (i * 11);
    }
    if (depth > 1 && (r4 != 0)) {
        return clobber_regs_and_jump(env, code, depth - 1);
    }
    longjmp(env, code + (int)(r4 == 0));
}

__attribute__((noinline))
static int64_t run_setjmp_frame(int s) {
    jmp_buf env;
    // Unmodified after setjmp (C11 guarantees preservation without volatile!)
    int64_t pre_a = 1001LL * s;
    int64_t pre_b = 2002LL * s;
    int64_t pre_c = 3003LL * s;
    int64_t pre_d = 4004LL * s;
    int64_t pre_e = 5005LL * s;

    // Modified after setjmp (MUST be volatile per C11 7.13.2.1p3!)
    volatile int64_t post_v1 = 10LL;
    volatile int64_t post_v2 = 20LL;

    int rc = setjmp(env);
    if (rc == 0) {
        post_v1 = 777LL;
        post_v2 = 888LL;
        clobber_regs_and_jump(env, 42, 4);
        return -1;
    }

    if (rc != 42 || post_v1 != 777LL || post_v2 != 888LL) {
        return -2;
    }
    return pre_a + pre_b + pre_c + pre_d + pre_e + post_v1 + post_v2 + rc;
}

int main(void) {
    int64_t got = run_setjmp_frame(g_seed);
    int64_t exp = (1001LL + 2002LL + 3003LL + 4004LL + 5005LL) + 777LL + 888LL + 42LL;
    if (got != exp) {
        printf("FAIL 10_setjmp_volatile_modified_locals got=%lld exp=%lld\n",
               (long long)got, (long long)exp);
        return 1;
    }

    printf("OK 10_setjmp_volatile_modified_locals checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
