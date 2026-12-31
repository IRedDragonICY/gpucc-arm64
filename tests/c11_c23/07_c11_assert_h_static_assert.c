// FLAGS: -std=c11
// <assert.h> static_assert macro at file, struct, union, and block scopes.

#include <assert.h>

static_assert(sizeof(int) >= 4, "file scope assert.h static_assert");

struct Box {
    int x;
    int y;
    static_assert(sizeof(int) <= sizeof(long long), "struct scope static_assert");
};

union UBox {
    int a;
    float b;
    static_assert(sizeof(float) == 4, "union scope static_assert");
};

int main(void) {
    static_assert(sizeof(struct Box) == 2 * sizeof(int), "block scope static_assert");
    struct Box b = { 3, 4 };
    assert(b.x + b.y == 7);
    return (b.x * b.y == 12) ? 0 : 1;
}
