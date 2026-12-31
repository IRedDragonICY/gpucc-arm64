/* C99 6.10.3: Empty macro arguments */
#define OPT_ADD(a, b) (0 a + 0 b)
#define SELECT3(a, b, c) (100 a + 10 b + 1 c)
#define IGNORE1(x) 42
#define PAIR_EMPTY(a, b) (a 1 + b 2)

int main(void) {
    int r1 = OPT_ADD(, + 7);          /* 0 + 0 + 7 = 7 */
    int r2 = OPT_ADD(+ 3, );          /* 0 + 3 + 0 = 3 */
    int r3 = OPT_ADD(, );             /* 0 */
    int r4 = SELECT3(, + 5, );        /* 100 + 15 + 1 = 116 */
    int r5 = IGNORE1();               /* 42 */
    int r6 = PAIR_EMPTY(, );          /* 3 */
    if (r1 != 7) return 1;
    if (r2 != 3) return 2;
    if (r3 != 0) return 3;
    if (r4 != 116) return 4;
    if (r5 != 42) return 5;
    if (r6 != 3) return 6;
    return 0;
}
