/* C99 6.10.3: Macros opening calls across expansion boundary and hidden commas */
static int add2(int a, int b) { return a + b; }
static int add3(int a, int b, int c) { return a + b + c; }

#define GET_FN(f) f
#define COMMA ,
#define ARGS_PAIR 15 COMMA 27
#define INVOKE3(f, x) f(x)

int main(void) {
    int r1 = GET_FN(add2)(10, 32);
    int r2 = INVOKE3(add3, 10 COMMA 20 COMMA 30);
    int r3 = add2(ARGS_PAIR);
    if (r1 != 42) return 1;
    if (r2 != 60) return 2;
    if (r3 != 42) return 3;
    return 0;
}
