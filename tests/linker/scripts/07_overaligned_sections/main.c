#include <stdint.h>

extern int a_data64, a_data4096, a_bss4096;
extern int b_data64, b_bss64;
extern const int b_ro4096;
_Alignas(4096) int main_data4096 = 333;

int main(void) {
    if (((uintptr_t)&a_data64 % 64) != 0) return 1;
    if (((uintptr_t)&a_data4096 % 4096) != 0) return 2;
    if (((uintptr_t)&a_bss4096 % 4096) != 0) return 3;
    if (((uintptr_t)&b_data64 % 64) != 0) return 4;
    if (((uintptr_t)&b_ro4096 % 4096) != 0) return 5;
    if (((uintptr_t)&b_bss64 % 64) != 0) return 6;
    if (((uintptr_t)&main_data4096 % 4096) != 0) return 7;
    if (a_data64 != 11 || a_data4096 != 111 || b_data64 != 22 || b_ro4096 != 222 || main_data4096 != 333) return 8;
    if (a_bss4096 != 0 || b_bss64 != 0) return 9;
    return 0;
}
