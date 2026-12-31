/* C99 6.10.3: Deeply nested macro calls and parenthesized commas in args */
#define ADD(a, b) ((a) + (b))
#define MUL(a, b) ((a) * (b))
#define SECOND(a, b) (b)
#define APPLY2(f, x, y) f(x, y)

int main(void) {
    int a = ADD(MUL(2, 3), ADD(4, MUL(5, 6))); /* 6 + (4 + 30) = 40 */
    int b = SECOND((1, 2, 3), (4, 5));         /* comma expr (4, 5) = 5 */
    int c = APPLY2(ADD, APPLY2(MUL, 3, 4), 8); /* 12 + 8 = 20 */
    if (a != 40) return 1;
    if (b != 5) return 2;
    if (c != 20) return 3;
    return 0;
}
