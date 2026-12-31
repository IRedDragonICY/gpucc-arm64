// FLAGS: -std=c11
// _Generic lvalue conversion strips top-level qualifiers, preserves pointed-to qualifiers.

int main(void) {
    const int ci = 10;
    volatile int vi = 20;
    const volatile int cvi = 30;

    // Lvalue conversion strips top-level const/volatile
    if (_Generic(ci, int: 1, const int: 2, default: 3) != 1) return 1;
    if (_Generic(vi, int: 1, volatile int: 2, default: 3) != 1) return 2;
    if (_Generic(cvi, int: 1, default: 3) != 1) return 3;

    // Pointed-to qualifiers are preserved
    int x = 1;
    int *p = &x;
    const int *cp = &x;
    volatile int *vp = &x;
    const volatile int *cvp = &x;
    int *const pc = &x; // top-level const on pointer itself is stripped -> int *

    #define PTR_TAG(e) _Generic((e), \
        int *: 1, \
        const int *: 2, \
        volatile int *: 3, \
        const volatile int *: 4, \
        default: 0)

    if (PTR_TAG(p) != 1) return 4;
    if (PTR_TAG(cp) != 2) return 5;
    if (PTR_TAG(vp) != 3) return 6;
    if (PTR_TAG(cvp) != 4) return 7;
    if (PTR_TAG(pc) != 1) return 8;
    return 0;
}
