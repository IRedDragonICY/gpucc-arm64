static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 6.10.3.1: Argument prescan before substitution vs '#' / '##' inhibition */
#define TWO 2
#define PAIR 10, 20
#define ADD(a, b) ((a) + (b))
#define CALL_ADD(args) ADD(args)
#define MIX(a, b) (a + b)
#define SHOW_AND_VAL(x) (str_eq(#x, "TWO") ? (x) : -1)

int main(void) {
    /* PAIR expands during prescan of CALL_ADD, then ADD receives 10, 20 */
    int r1 = CALL_ADD(PAIR);
    /* Inside SHOW_AND_VAL(TWO): #x sees unexpanded TWO, (x) sees expanded 2 */
    int r2 = SHOW_AND_VAL(TWO);
    int r3 = MIX(TWO, 40);
    if (r1 != 30) return 1;
    if (r2 != 2) return 2;
    if (r3 != 42) return 3;
    return 0;
}
