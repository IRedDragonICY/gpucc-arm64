/* C99 6.4 / 6.10.3: Adjacent macro tokens must NOT accidentally fuse when re-lexed */
#define MINUS -
#define PLUS +
#define LT <

int main(void) {
    int a = 10, b = 3;
    /* Must expand to 'a - - b' (= 13), NOT 'a -- b' (syntax error)! */
    int r1 = a MINUS MINUS b;
    /* Must expand to 'a + + b' (= 13), NOT 'a ++ b'! */
    int r2 = a PLUS PLUS b;
    /* Must expand to '(1 < 2) && (3 < 4)', check '<' next to '=' doesn't fuse */
    int r3 = a - - b;
    int c = 5;
    int r4 = c-- - 1; /* maximal munch: (c--) - 1 = 4, c becomes 4 */
    if (r1 != 13) return 1;
    if (r2 != 13) return 2;
    if (r3 != 13) return 3;
    if (r4 != 4 || c != 4) return 4;
    return 0;
}
