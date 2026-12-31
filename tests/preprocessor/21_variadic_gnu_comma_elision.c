/* GNU C99 extension: ', ##__VA_ARGS__' comma elision */
static int acc1(int a) { return a; }
static int acc2(int a, int b) { return a + b; }
static int acc3(int a, int b, int c) { return a + b + c; }

#define CALL_A(fn, first, ...) fn(first, ##__VA_ARGS__)

int main(void) {
    int r1 = CALL_A(acc1, 10);
    int r2 = CALL_A(acc2, 10, 20);
    int r3 = CALL_A(acc3, 10, 20, 30);
    if (r1 != 10) return 1;
    if (r2 != 30) return 2;
    if (r3 != 60) return 3;
    return 0;
}
