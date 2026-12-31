// FLAGS: -std=c11
// Anonymous struct inside union and anonymous union inside struct: member access, &, ->, offsetof.

#include <stddef.h>

struct Vec2 {
    union {
        struct {
            int x;
            int y;
        };
        int coords[2];
    };
};

struct Tagged {
    int kind;
    union {
        int i_val;
        double d_val;
    };
};

_Static_assert(offsetof(struct Vec2, x) == 0, "x offset");
_Static_assert(offsetof(struct Vec2, y) == sizeof(int), "y offset");
_Static_assert(offsetof(struct Tagged, i_val) == offsetof(struct Tagged, d_val), "union alias");

int main(void) {
    struct Vec2 v;
    v.x = 11;
    v.y = 22;
    if (v.coords[0] != 11 || v.coords[1] != 22) return 1;

    int *py = &v.y;
    *py = 33;
    if (v.coords[1] != 33) return 2;

    struct Vec2 *pv = &v;
    pv->x += 9;
    if (v.coords[0] != 20) return 3;

    struct Tagged t;
    t.kind = 1;
    t.i_val = 99;
    if (t.i_val != 99) return 4;
    t.kind = 2;
    t.d_val = 6.25;
    if (t.d_val != 6.25) return 5;
    return 0;
}
