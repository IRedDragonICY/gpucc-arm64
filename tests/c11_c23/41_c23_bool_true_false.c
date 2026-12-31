// FLAGS: -std=c23
// C23 keywords bool, true, false without <stdbool.h>: sizeof, _Generic, conversions, bitfields.

static_assert(sizeof(bool) == 1);
static_assert(sizeof(true) == 1);
static_assert(sizeof(false) == 1);
static_assert(true == 1 && false == 0);
static_assert(_Generic(true, bool: 1, int: 0) == 1);
static_assert(_Generic(false, bool: 1, int: 0) == 1);

struct Flags {
    bool a : 1;
    bool b : 1;
    bool c : 1;
};

int main(void) {
    bool b1 = 42;
    bool b2 = 0;
    bool b3 = 0.25;
    bool b4 = 0.0;
    int x = 1;
    bool b5 = &x;
    bool b6 = nullptr;

    if (!b1 || b2 || !b3 || b4 || !b5 || b6) return 1;
    if (true + true != 2) return 2;
    if (!false != true) return 3;

    struct Flags f = { true, false, 7 };
    if (!f.a || f.b || !f.c) return 4;
    return 0;
}
