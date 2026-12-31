// FLAGS: -std=c99 -pedantic-errors
// Positive guard: valid const and pointer-qualifier combinations in strict C99

struct ValBox {
    int x;
    int y;
};

int test_const_pointer_variations(void) {
    int a = 10;
    int b = 20;

    /* Pointer to const int: repointing the pointer itself is valid */
    const int *p = &a;
    p = &b;

    /* Const pointer to non-const int: mutating the pointee is valid */
    int * const q = &a;
    *q = 42;

    /* Copying a const struct by value at initialization is valid */
    const struct ValBox s = { 1, 2 };
    struct ValBox copy = s;
    copy.x += *p + *q;

    return copy.x + copy.y;
}
