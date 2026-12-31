// FLAGS: -std=c11
// _Alignof on basic types, pointers, arrays, structs, unions, and <stddef.h> max_align_t.

#include <stddef.h>

struct Mixed {
    char c;
    double d;
    short s;
};

union UMixed {
    char c[3];
    long long ll;
};

_Static_assert(_Alignof(char) == 1, "alignof char");
_Static_assert(_Alignof(short) >= 1 && (_Alignof(short) & (_Alignof(short) - 1)) == 0, "pow2 short");
_Static_assert(_Alignof(int) >= 1 && (_Alignof(int) & (_Alignof(int) - 1)) == 0, "pow2 int");
_Static_assert(_Alignof(long long) >= _Alignof(int), "alignof ll >= int");
_Static_assert(_Alignof(void *) >= 4, "alignof ptr");
_Static_assert(_Alignof(int[10]) == _Alignof(int), "alignof array == elem");
_Static_assert(_Alignof(struct Mixed) == _Alignof(double), "alignof struct");
_Static_assert(_Alignof(union UMixed) == _Alignof(long long), "alignof union");
_Static_assert(_Alignof(max_align_t) >= _Alignof(long double), "max_align_t >= long double");
_Static_assert(_Alignof(max_align_t) >= _Alignof(long long), "max_align_t >= long long");
_Static_assert(_Alignof(max_align_t) >= _Alignof(void *), "max_align_t >= void*");

int main(void) {
    if (sizeof(struct Mixed) % _Alignof(struct Mixed) != 0) return 1;
    if (sizeof(union UMixed) % _Alignof(union UMixed) != 0) return 2;
    if (sizeof(max_align_t) < _Alignof(max_align_t)) return 3;
    return 0;
}
