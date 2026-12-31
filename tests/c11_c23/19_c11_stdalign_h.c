// FLAGS: -std=c11
// <stdalign.h> macros alignas, alignof, __alignas_is_defined, __alignof_is_defined.

#include <stdalign.h>
#include <stdint.h>

#if !defined(__alignas_is_defined) || (__alignas_is_defined != 1)
#error "Expected __alignas_is_defined == 1"
#endif

#if !defined(__alignof_is_defined) || (__alignof_is_defined != 1)
#error "Expected __alignof_is_defined == 1"
#endif

alignas(32) int g_buf[4] = { 10, 20, 30, 40 };

int main(void) {
    alignas(32) double d = 4.5;
    if (alignof(double) < 4) return 1;
    if (((uintptr_t)g_buf % 32) != 0) return 2;
    if (((uintptr_t)&d % 32) != 0) return 3;
    if (g_buf[0] + g_buf[3] != 50 || d != 4.5) return 4;
    return 0;
}
