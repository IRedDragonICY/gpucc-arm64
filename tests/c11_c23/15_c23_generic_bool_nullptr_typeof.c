// FLAGS: -std=c23
// _Generic interacting with C23 bool/true/false, nullptr_t, typeof, and fixed-underlying-type enums.

#include <stddef.h>

enum Small : unsigned char { S0 = 0, S1 = 1 };

int main(void) {
    if (_Generic(true, bool: 1, int: 2, default: 0) != 1) return 1;
    if (_Generic(false, bool: 1, int: 2, default: 0) != 1) return 2;
    if (_Generic(nullptr, nullptr_t: 1, void *: 2, default: 0) != 1) return 3;

    // In C23 §6.7.2.2, an enum with fixed underlying type T is compatible with T (and distinct from int)
    enum Small s = S1;
    if (_Generic(s, enum Small: 1, int: 2, default: 0) != 1) return 4;
    if (_Generic(s, unsigned char: 1, int: 2, default: 0) != 1) return 5;

    const int cx = 5;
    typeof(cx) cy = 6;
    typeof_unqual(cx) uy = 7;
    if (_Generic(&cy, const int *: 1, int *: 2, default: 0) != 1) return 6;
    if (_Generic(&uy, const int *: 1, int *: 2, default: 0) != 2) return 7;
    return 0;
}
