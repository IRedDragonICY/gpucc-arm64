// FLAGS: -std=c17
// Verify __STDC_VERSION__ == 201710L and C11/C17 core constructs + C23 ident compatibility.

#if !defined(__STDC_VERSION__) || (__STDC_VERSION__ != 201710L)
#error "Expected __STDC_VERSION__ == 201710L under -std=c17"
#endif

_Static_assert(__STDC_VERSION__ == 201710L, "C17 version check");

int main(void) {
    int nullptr = 10;
    int constexpr = 20;
    int bool = 30;
    int alignas = 40;
    int r = _Generic(nullptr, int: nullptr + constexpr + bool + alignas, default: 0);
    if (r != 100) return 1;
    return 0;
}
