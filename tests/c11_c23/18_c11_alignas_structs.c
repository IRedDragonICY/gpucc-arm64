// FLAGS: -std=c11
// _Alignas on struct members: offsetof, sizeof, _Alignof, and arrays of over-aligned structs.

#include <stddef.h>
#include <stdint.h>

struct CacheLinePair {
    char tag;
    _Alignas(64) int counter;
    char tail;
};

struct Align16Member {
    short a;
    _Alignas(16) short b;
    short c;
};

_Static_assert(_Alignof(struct CacheLinePair) == 64, "struct align 64");
_Static_assert(offsetof(struct CacheLinePair, counter) == 64, "member offset 64");
_Static_assert(sizeof(struct CacheLinePair) == 128, "struct size 128");
_Static_assert(_Alignof(struct Align16Member) == 16, "struct align 16");
_Static_assert(offsetof(struct Align16Member, b) == 16, "member offset 16");
_Static_assert(sizeof(struct Align16Member) == 32, "struct size 32");

int main(void) {
    struct CacheLinePair arr[3];
    for (int i = 0; i < 3; ++i) {
        arr[i].tag = (char)('A' + i);
        arr[i].counter = 100 + i;
        arr[i].tail = (char)('x' + i);
        if (((uintptr_t)&arr[i] % 64) != 0) return 1;
        if (((uintptr_t)&arr[i].counter % 64) != 0) return 2;
    }
    if (arr[2].counter != 102 || arr[1].tag != 'B' || arr[0].tail != 'x') return 3;

    struct Align16Member m = { 1, 2, 3 };
    if (((uintptr_t)&m.b % 16) != 0) return 4;
    if (m.a + m.b + m.c != 6) return 5;
    return 0;
}
