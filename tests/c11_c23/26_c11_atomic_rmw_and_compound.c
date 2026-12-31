// FLAGS: -std=c11
// _Atomic fetch_add/sub/or/and/xor and direct compound assignment / ++ / -- operators.

#include <stdatomic.h>

int main(void) {
    _Atomic(int) x = 10;

    if (atomic_fetch_add(&x, 5) != 10) return 1;
    if (atomic_load(&x) != 15) return 2;

    if (atomic_fetch_sub(&x, 7) != 15) return 3;
    if (atomic_load(&x) != 8) return 4;

    if (atomic_fetch_or(&x, 0x35) != 8) return 5;
    if (atomic_load(&x) != 0x3D) return 6;

    if (atomic_fetch_and(&x, 0x0F) != 0x3D) return 7;
    if (atomic_load(&x) != 0x0D) return 8;

    if (atomic_fetch_xor(&x, 0x07) != 0x0D) return 9;
    if (atomic_load(&x) != 0x0A) return 10;

    // Direct operators on _Atomic objects
    if (++x != 11) return 11;
    if (x++ != 11) return 12;
    if (x != 12) return 13;
    if (--x != 11) return 14;
    if (x-- != 11) return 15;
    if (x != 10) return 16;

    x += 20;
    if (x != 30) return 17;
    x -= 6;
    if (x != 24) return 18;
    x |= 0x03;
    if (x != 27) return 19;
    x &= 0x1F;
    if (x != 27) return 20;
    x ^= 0x0F;
    if (x != 20) return 21;
    return 0;
}
