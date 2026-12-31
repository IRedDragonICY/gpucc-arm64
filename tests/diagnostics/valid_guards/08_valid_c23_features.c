// FLAGS: -std=c2x -pedantic-errors
// Positive guard: valid ISO C23 features under strict -std=c2x -pedantic-errors.

#include <stddef.h>

static_assert(__STDC_VERSION__ >= 202000L);

#define GUARD_C23_PRESENT 1
#ifdef GUARD_C23_ABSENT
#error "unreachable"
#elifdef GUARD_C23_PRESENT
#  if !defined(__clang__) || __clang_major__ >= 19
constexpr int G_C23_K = 1'000'000;
#  else
static const int G_C23_K = 1'000'000;
#  endif
#else
#error "unreachable"
#endif

#define ADD_OPT(a, ...) ((a) __VA_OPT__(+ __VA_ARGS__))

enum GuardSmall : unsigned char {
    GS_ZERO = 0,
    GS_MAX = 255
};

static_assert(sizeof(enum GuardSmall) == 1);

[[maybe_unused]] static int helper_unnamed(int, int b) {
    return b + 1;
}

int valid_c23_guard(int k) {
    bool flag = true;
    void *np = nullptr;
    const int ci = 5;
    typeof_unqual(ci) mut = ci;
    mut += 1;

    int arr[4] = {};
    enum GuardSmall es = GS_MAX;

    int acc = ADD_OPT(10, ) + ADD_OPT(10, 5);
    switch (k) {
        case 1:
            int c1_var = 3;
            acc += c1_var;
            [[fallthrough]];
        case 2:
            acc += 4;
            break;
        default:
    }
    if (flag && np == nullptr) {
        goto done;
    }
done:
    return acc + mut + arr[0] + (int)es + G_C23_K + helper_unnamed(0, k);
}
