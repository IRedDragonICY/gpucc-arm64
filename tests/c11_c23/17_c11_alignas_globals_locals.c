// FLAGS: -std=c11
// _Alignas(N) and _Alignas(type) on globals, static locals, and stack locals (up to 64-byte aligned).

#include <stdint.h>

_Alignas(16) int g_a16 = 1;
_Alignas(32) int g_a32 = 2;
_Alignas(64) int g_a64 = 3;
_Alignas(64) char g_bss64[16];
_Alignas(double) char g_adouble = 'x';
_Alignas(0) int g_a0 = 7;

static int check_stack_align(int depth) {
    volatile char pad[13];
    pad[0] = (char)depth;
    _Alignas(16) int loc16 = depth + 1;
    _Alignas(32) int loc32 = depth + 2;
    _Alignas(64) int loc64 = depth + 3;
    _Alignas(double) char loc_d = 'z';

    if (((uintptr_t)&loc16 % 16) != 0) return 10;
    if (((uintptr_t)&loc32 % 32) != 0) return 11;
    if (((uintptr_t)&loc64 % 64) != 0) return 12;
    if (((uintptr_t)&loc_d % _Alignof(double)) != 0) return 13;
    if (loc16 + loc32 + loc64 != 3 * depth + 6) return 14;
    (void)pad[0];

    if (depth > 0) {
        return check_stack_align(depth - 1);
    }
    return 0;
}

int main(void) {
    static _Alignas(64) int s_loc64 = 99;

    if (((uintptr_t)&g_a16 % 16) != 0) return 1;
    if (((uintptr_t)&g_a32 % 32) != 0) return 2;
    if (((uintptr_t)&g_a64 % 64) != 0) return 3;
    if (((uintptr_t)g_bss64 % 64) != 0) return 4;
    if (((uintptr_t)&g_adouble % _Alignof(double)) != 0) return 5;
    if (((uintptr_t)&s_loc64 % 64) != 0) return 6;
    if (g_a16 + g_a32 + g_a64 + g_a0 + s_loc64 != 112) return 7;

    int rc = check_stack_align(5);
    if (rc != 0) return rc;
    return 0;
}
