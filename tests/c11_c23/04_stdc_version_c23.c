// FLAGS: -std=c23
// Verify __STDC_VERSION__ == 202311L (or >= 202000L on legacy GCC 13 -std=c2x) and C23 keywords.

#if defined(__GNUC__) && !defined(__clang__) && __GNUC__ < 14
#if !defined(__STDC_VERSION__) || (__STDC_VERSION__ < 202000L)
#error "Expected __STDC_VERSION__ >= 202000L under GCC 13 -std=c2x"
#endif
static_assert(__STDC_VERSION__ >= 202000L);
#else
#if !defined(__STDC_VERSION__) || (__STDC_VERSION__ != 202311L)
#error "Expected __STDC_VERSION__ == 202311L under -std=c23"
#endif
static_assert(__STDC_VERSION__ == 202311L);
#endif

int main(void) {
    const int v = 0b1010'0101;
    bool ok = (v == 165);
    void *p = nullptr;
    if (!ok) return 1;
    if (p != nullptr) return 2;
    if (alignof(int) < 1) return 3;
    return 0;
}
