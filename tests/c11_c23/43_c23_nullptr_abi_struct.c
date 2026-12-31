// FLAGS: -std=c23
// nullptr_t ABI: passing/returning nullptr_t, storing in structs/arrays, typeof(nullptr).

#include <stddef.h>

struct HoldNull {
    int tag;
    nullptr_t np;
    int after;
};

static nullptr_t echo_null(nullptr_t n, int *out_ok) {
    if (n == nullptr) {
        *out_ok = 1;
    }
    return n;
}

int main(void) {
    typeof(nullptr) n1 = nullptr;
    nullptr_t n2 = n1;
    if (_Generic(n1, nullptr_t: 1, default: 0) != 1) return 1;

    int ok = 0;
    nullptr_t ret = echo_null(n2, &ok);
    if (!ok || ret != nullptr) return 2;

    struct HoldNull h = { 10, nullptr, 20 };
    if (h.tag != 10 || h.np != nullptr || h.after != 20) return 3;

    nullptr_t arr[3] = { nullptr, nullptr, nullptr };
    for (int i = 0; i < 3; ++i) {
        void *p = arr[i];
        if (p != nullptr) return 4;
    }
    return 0;
}
