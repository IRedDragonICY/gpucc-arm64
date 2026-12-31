// FLAGS: -std=c99
// Verify __STDC_VERSION__ == 199901L and C23 keywords remain ordinary identifiers in C99.

#if !defined(__STDC_VERSION__) || (__STDC_VERSION__ != 199901L)
#error "Expected __STDC_VERSION__ == 199901L under -std=c99"
#endif

struct C23IdentFields {
    int bool;
    int true;
    int false;
    int nullptr;
    int constexpr;
    int alignas;
    int alignof;
    int static_assert;
    int thread_local;
    int typeof;
    int typeof_unqual;
};

static int use_c23_names(int bool, int true, int false, int nullptr, int constexpr) {
    int alignas = bool + 1;
    int alignof = true + 2;
    int static_assert = false + 3;
    int thread_local = nullptr + 4;
    int typeof = constexpr + 5;
    int typeof_unqual = alignas + alignof + static_assert + thread_local + typeof;
    return typeof_unqual;
}

int main(void) {
    struct C23IdentFields s = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 };
    int sum = s.bool + s.true + s.false + s.nullptr + s.constexpr
            + s.alignas + s.alignof + s.static_assert + s.thread_local
            + s.typeof + s.typeof_unqual;
    if (sum != 66) return 1;
    if (use_c23_names(10, 20, 30, 40, 50) != 165) return 2;
    if (__STDC_VERSION__ != 199901L) return 3;
    return 0;
}
