// FLAGS: -std=c11
// _Noreturn and <stdnoreturn.h> noreturn specifier with setjmp/longjmp and exit().

#include <setjmp.h>
#include <stdlib.h>
#include <stdnoreturn.h>

static jmp_buf g_jmp;

_Noreturn static void jump_out(int val) {
    longjmp(g_jmp, val);
}

noreturn static void finish_ok(int code) {
    exit(code);
}

int main(void) {
    volatile int state = 0;
    int jumped = setjmp(g_jmp);
    if (jumped == 0) {
        state = 1;
        jump_out(77);
    }
    if (jumped != 77 || state != 1) {
        finish_ok(1);
    }
    finish_ok(0);
}
