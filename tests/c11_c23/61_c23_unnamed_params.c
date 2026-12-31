// FLAGS: -std=c23
// C23 unnamed parameters in function definitions (leading, trailing, all unnamed, variadic, callbacks).

#include <stdarg.h>

static int add_second(int, int b) {
    return b + 1;
}

static int take_first(int a, double, const char *) {
    return a * 2;
}

static int all_unnamed(int, double, void *) {
    return 42;
}

static int sum_after_first(int, int count, ...) {
    va_list ap;
    va_start(ap, count);
    int s = 0;
    for (int i = 0; i < count; ++i) {
        s += va_arg(ap, int);
    }
    va_end(ap);
    return s;
}

static int callback_impl(void *, int x, int) {
    return x + 100;
}

int main(void) {
    if (add_second(999, 10) != 11) return 1;
    if (take_first(7, 3.14, "ignored") != 14) return 2;
    if (all_unnamed(1, 2.0, nullptr) != 42) return 3;
    if (sum_after_first(99, 3, 5, 6, 7) != 18) return 4;

    int (*cb)(void *, int, int) = callback_impl;
    if (cb(nullptr, 23, 0) != 123) return 5;
    return 0;
}
