// FLAGS: -std=c23
// C23 typeof(type) and typeof(expr): scalars, pointers, structs, unevaluated expr, preserves const.

struct Pair {
    int a;
    double b;
};

static int add1(int x) { return x + 1; }

int main(void) {
    typeof(int) a = 10;
    typeof(a) b = 20;
    if (a + b != 30) return 1;

    // Preserves const qualifier
    const int ci = 5;
    typeof(ci) ci2 = 7;
    if (_Generic(&ci2, const int *: 1, int *: 2, default: 0) != 1) return 2;

    // Nested typeof and pointers
    typeof(typeof(int *)) p = &a;
    if (*p != 10) return 3;

    // Struct and function pointer
    struct Pair pr = { 3, 4.5 };
    typeof(pr) pr2 = { 6, 7.5 };
    if (pr2.a != 6 || pr2.b != 7.5) return 4;

    typeof(&add1) fp = add1;
    if (fp(41) != 42) return 5;

    // Non-VLA expression inside typeof must NOT be evaluated
    int side = 0;
    typeof(++side) z = 99;
    if (side != 0 || z != 99) return 6;
    return 0;
}
