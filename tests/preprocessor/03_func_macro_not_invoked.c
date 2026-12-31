/* C99 6.10.3: Function-like macro not followed by '(' must NOT expand */
static int foo(int x) { return x + 100; }
#define foo(x) ((x) * 2)

int main(void) {
    int (*fp)(int) = foo;        /* not followed by '(': refers to C function */
    int a = fp(5);               /* 105 */
    int b = (foo)(5);            /* parenthesized name: refers to C function -> 105 */
    int c = foo(5);              /* macro invocation -> 10 */
    if (a != 105) return 1;
    if (b != 105) return 2;
    if (c != 10) return 3;
    return 0;
}
