// FLAGS: -std=c23
// C23 empty {} universal zero-initializer for scalars, pointers, bool, structs, unions, arrays, compound literals.

struct Inner {
    int a;
    double b;
};

struct Outer {
    int id;
    struct Inner in;
    void *ptr;
};

union UVal {
    long long ll;
    double d;
};

static int g_x = {};
static struct Outer g_o = {};

int main(void) {
    int x = {};
    double d = {};
    int *p = {};
    bool b = {};
    struct Outer o = {};
    union UVal u = {};
    int arr[5] = {};
    int mat[3][4] = {};

    if (g_x != 0 || g_o.id != 0 || g_o.in.b != 0.0 || g_o.ptr != nullptr) return 1;
    if (x != 0 || d != 0.0 || p != nullptr || b != false) return 2;
    if (o.id != 0 || o.in.a != 0 || o.in.b != 0.0 || o.ptr != nullptr) return 3;
    if (u.ll != 0) return 4;

    for (int i = 0; i < 5; ++i) {
        if (arr[i] != 0) return 5;
    }
    for (int r = 0; r < 3; ++r) {
        for (int c = 0; c < 4; ++c) {
            if (mat[r][c] != 0) return 6;
        }
    }

    // Compound literals with empty {}
    struct Outer cl = (struct Outer){};
    if (cl.id != 0 || cl.in.a != 0 || cl.ptr != nullptr) return 7;
    int *cp = (int[4]){};
    if (cp[0] != 0 || cp[3] != 0) return 8;
    return 0;
}
