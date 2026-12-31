// No // FLAGS: directive -> runner defaults to -std=c17.
// Verify default standard is C17 and C11/C17 features work out of the box.

#if !defined(__STDC_VERSION__) || (__STDC_VERSION__ < 201710L)
#error "Expected default standard >= C17 (201710L)"
#endif

_Static_assert(sizeof(int) >= 4, "int at least 32 bits");

struct Wrap {
    union {
        int i;
        unsigned int u;
    };
};

int main(void) {
    struct Wrap w = { .i = 42 };
    int v = _Generic(w.u, unsigned int: 7, default: 0);
    if (w.u != 42u || v != 7) return 1;
    return 0;
}
