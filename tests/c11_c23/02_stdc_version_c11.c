// FLAGS: -std=c11
// Verify __STDC_VERSION__ == 201112L and C23-only keywords remain ordinary identifiers in C11.

#if !defined(__STDC_VERSION__) || (__STDC_VERSION__ != 201112L)
#error "Expected __STDC_VERSION__ == 201112L under -std=c11"
#endif

_Static_assert(__STDC_VERSION__ == 201112L, "C11 version check");

struct C23Idents {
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

int main(void) {
    int bool = 1;
    int true = 2;
    int false = 3;
    int nullptr = 4;
    int constexpr = 5;
    int alignas = 6;
    int alignof = 7;
    int static_assert = 8;
    int thread_local = 9;
    int typeof = 10;
    int typeof_unqual = 11;

    struct C23Idents s = {
        bool, true, false, nullptr, constexpr,
        alignas, alignof, static_assert, thread_local, typeof, typeof_unqual
    };
    int total = s.bool + s.true + s.false + s.nullptr + s.constexpr
              + s.alignas + s.alignof + s.static_assert + s.thread_local
              + s.typeof + s.typeof_unqual;
    if (total != 66) return 1;
    return 0;
}
