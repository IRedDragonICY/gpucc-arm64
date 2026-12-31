// FLAGS: -std=c23
// C23 standard [[...]] attributes: maybe_unused, nodiscard, deprecated, fallthrough, noreturn.

#include <stdlib.h>

[[nodiscard]] static int compute_val(int x) {
    return x * 3;
}

[[nodiscard("result matters")]] static int compute_val2(int x) {
    return x + 5;
}

[[deprecated]] static int old_helper(int x) {
    return x;
}

[[deprecated("use compute_val")]] static int old_helper2(int x) {
    return x + 1;
}

[[noreturn]] static void bail_out(int code) {
    exit(code);
}

[[maybe_unused]] static int unused_helper(void) {
    return 0;
}

struct [[maybe_unused]] TaggedData {
    int v;
};

static int classify([[maybe_unused]] int unused_arg, int k) {
    [[maybe_unused]] int unused_local = 99;
    int acc = 0;
    switch (k) {
        case 1:
            acc += 10;
            [[fallthrough]];
        case 2:
            acc += 20;
            break;
        default:
            acc = -1;
            break;
    }
    return acc;
}

int main(void) {
    int a = compute_val(4);
    int b = compute_val2(a);
    int c = classify(123, 1);
    int d = old_helper(2) + old_helper2(3);
    if (a != 12 || b != 17 || c != 30 || d != 6) {
        bail_out(1);
    }
    return 0;
}
