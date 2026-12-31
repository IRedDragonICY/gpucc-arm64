// FLAGS: -std=c23
// C23 nullptr & <stddef.h> nullptr_t: sizeof, conversions, comparisons, _Generic, ternary.

#include <stddef.h>

static_assert(sizeof(nullptr) == sizeof(void *));
static_assert(sizeof(nullptr_t) == sizeof(void *));
static_assert(_Generic(nullptr, nullptr_t: 1, void *: 2, default: 0) == 1);

static int dummy_fn(int x) { return x + 1; }

int main(void) {
    void *vp = nullptr;
    int *ip = nullptr;
    const char *cp = nullptr;
    int (*fp)(int) = nullptr;
    bool b = nullptr;

    if (vp != nullptr) return 1;
    if (ip != nullptr) return 2;
    if (cp != nullptr) return 3;
    if (fp != nullptr) return 4;
    if (b != false) return 5;
    if (!(nullptr == nullptr)) return 6;
    if (nullptr != nullptr) return 7;
    if (!(nullptr == NULL)) return 8;
    if (!(nullptr == 0)) return 9;

    int v = 5;
    ip = &v;
    fp = dummy_fn;
    if (ip == nullptr || !(ip != nullptr)) return 10;
    if (fp == nullptr || !(fp != nullptr)) return 11;

    // Ternary with nullptr
    int *t1 = (v > 0) ? ip : nullptr;
    int *t2 = (v < 0) ? ip : nullptr;
    if (t1 != &v || t2 != nullptr) return 12;
    return 0;
}
