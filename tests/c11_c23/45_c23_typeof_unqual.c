// FLAGS: -std=c23
// C23 typeof_unqual strips const, volatile, restrict, and _Atomic qualifiers.

#include <stdatomic.h>

int main(void) {
    // Strip const -> assignable!
    typeof_unqual(const int) y = 1;
    y = 2;
    if (y != 2) return 1;
    if (_Generic(&y, int *: 1, const int *: 2, default: 0) != 1) return 2;

    // Strip volatile and const volatile
    const volatile long cvl = 10L;
    typeof_unqual(cvl) ul = 20L;
    ul += 5L;
    if (ul != 25L) return 3;
    if (_Generic(&ul, long *: 1, default: 0) != 1) return 4;

    // Strip _Atomic
    _Atomic(int) ai = 50;
    typeof_unqual(ai) plain = atomic_load(&ai);
    plain += 7;
    if (plain != 57) return 5;
    if (_Generic(&plain, int *: 1, _Atomic(int) *: 2, default: 0) != 1) return 6;

    // Strip top-level const on pointer, preserving pointed-to const
    const int val = 9;
    const int *const cpc = &val;
    typeof_unqual(cpc) cp = cpc;
    cp = nullptr;
    if (cp != nullptr) return 7;
    if (_Generic(&cp, const int **: 1, default: 0) != 1) return 8;
    return 0;
}
