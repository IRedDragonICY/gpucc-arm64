// FLAGS: -std=c23
// C23 __VA_OPT__: empty vs non-empty variadic args, commas, stringification, token pasting, nesting.

#include <stdarg.h>
#include <string.h>

static int sum_n(int count, ...) {
    va_list ap;
    va_start(ap, count);
    int total = 0;
    for (int i = 0; i < count; ++i) {
        total += va_arg(ap, int);
    }
    va_end(ap);
    return total;
}

#define CALL_SUM(cnt, ...) sum_n(cnt __VA_OPT__(,) __VA_ARGS__)
#define OPT_FLAG(...) 100 __VA_OPT__(+ 23)
#define OPT_STR(head, ...) head __VA_OPT__(": " #__VA_ARGS__)
#define PASTE_OPT(a, ...) a ## __VA_OPT__(__VA_ARGS__)
#define EMPTY_ARG

int main(void) {
    // Empty variadic args
    if (CALL_SUM(0) != 0) return 1;
    // Macro expanding to empty tokens counts as empty for __VA_OPT__
    if (CALL_SUM(0, EMPTY_ARG) != 0) return 2;
    // Single and multiple variadic args
    if (CALL_SUM(1, 42) != 42) return 3;
    if (CALL_SUM(3, 10, 20, 30) != 60) return 4;

    // Zero-parameter variadic macro
    if (OPT_FLAG() != 100) return 5;
    if (OPT_FLAG(EMPTY_ARG) != 100) return 6;
    if (OPT_FLAG(x) != 123) return 7;
    if (OPT_FLAG(x, y, z) != 123) return 8;

    // Stringification inside __VA_OPT__
    const char *s0 = OPT_STR("tag");
    const char *s1 = OPT_STR("tag", alpha, beta);
    if (strcmp(s0, "tag") != 0) return 9;
    if (strcmp(s1, "tag: alpha, beta") != 0) return 10;

    // Token pasting with __VA_OPT__
    int var_1 = 77;
    int var_ = 88;
    if (PASTE_OPT(var_) != 88) return 11;
    if (PASTE_OPT(var_, 1) != 77) return 12;
    return 0;
}
