// FLAGS: -std=c11
// _Generic inside _Static_assert, array bounds, enum/switch ICE, and as an assignable lvalue.

_Static_assert(_Generic(1.0, double: 4, default: 1) == 4, "_Generic in _Static_assert");

enum {
    GEN_ENUM_VAL = _Generic(10ULL, unsigned long long: 8, default: 0)
};
_Static_assert(GEN_ENUM_VAL == 8, "_Generic in enum");

int main(void) {
    int arr[_Generic(1.0, double: 4, default: 1)];
    if (sizeof(arr) != 4 * sizeof(int)) return 1;

    int x = 10;
    double d = 2.5;

    // _Generic yielding an lvalue
    _Generic(x, int: x, double: d) = 99;
    if (x != 99) return 2;

    int *px = &_Generic(x, int: x, default: x);
    if (px != &x) return 3;

    ++_Generic(x, int: x);
    if (x != 100) return 4;

    _Generic(d, int: x, double: d) = 7.25;
    if (d != 7.25) return 5;

    int sw = 0;
    switch (GEN_ENUM_VAL) {
        case _Generic(10ULL, unsigned long long: 8, default: 0):
            sw = 1;
            break;
        default:
            sw = 2;
            break;
    }
    if (sw != 1) return 6;
    return 0;
}
