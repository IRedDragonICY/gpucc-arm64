#ifndef VARIADIC_ABI_HELPER_H
#define VARIADIC_ABI_HELPER_H

#include <stdint.h>

struct VarPair {
    int32_t x;
    int32_t y;
};

// Format string tokens:
// 'i' -> int32_t, 'L' -> int64_t, 'd' -> double, 'p' -> const int32_t*, 's' -> struct VarPair
double xtu_variadic_accumulate(const char *fmt, ...);

#endif
