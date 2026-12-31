// FLAGS: -std=c23
// C23 1-argument static_assert(expr) and _Static_assert(expr) without <assert.h>.

static_assert(1);
static_assert(2 + 2 == 4);
static_assert(sizeof(char) == 1, "2-arg still works");
_Static_assert(3 * 3 == 9);
_Static_assert(true);

struct S {
    int a;
    static_assert(sizeof(int) >= 4);
    _Static_assert(alignof(int) >= 1);
};

union U {
    int a;
    long b;
    static_assert(sizeof(long) >= sizeof(int));
};

int main(void) {
    static_assert(sizeof(struct S) >= 4);
    _Static_assert(sizeof(union U) >= sizeof(long));
    {
        enum { K = 7 };
        static_assert(K * 6 == 42);
    }
    return 0;
}
