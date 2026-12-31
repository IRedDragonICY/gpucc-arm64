// FLAGS: -std=c11
// _Static_assert at file scope, inside struct/union, nested structs, and block scopes.

#include <stddef.h>

enum { CONST_A = 16, CONST_B = 32 };

_Static_assert(1, "truthy literal");
_Static_assert(CONST_A * 2 == CONST_B, "enum arithmetic");
_Static_assert(sizeof(char) == 1, "sizeof char");
_Static_assert(_Alignof(long long) >= _Alignof(char), "alignof ordering");

struct Packet {
    unsigned char tag;
    unsigned short len;
    unsigned int payload;
    _Static_assert(sizeof(unsigned int) == 4, "inside struct");
    struct Inner {
        long long ts;
        _Static_assert(sizeof(long long) == 8, "inside nested struct");
    } inner;
};

union Variant {
    int i;
    double d;
    _Static_assert(sizeof(double) >= sizeof(int), "inside union");
};

_Static_assert(offsetof(struct Packet, payload) >= 4, "offsetof ICE");
_Static_assert(sizeof(union Variant) >= sizeof(double), "union size");

int main(void) {
    _Static_assert(sizeof(struct Packet) >= 16, "block scope static_assert");
    int acc = 0;
    for (int i = 0; i < 4; ++i) {
        _Static_assert(CONST_A == 16, "loop block static_assert");
        if (i == 2) {
            _Static_assert(CONST_B == 32, "if block static_assert");
            acc += i;
        }
    }
    switch (acc) {
        case 2: {
            _Static_assert(2 + 2 == 4, "switch block static_assert");
            acc += 10;
            break;
        }
        default:
            return 1;
    }
    return acc == 12 ? 0 : 2;
}
