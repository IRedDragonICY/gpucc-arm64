/* C99 6.10.3: Function-like macros vs space before '(' in definition */
#define ADD(a, b) ((a) + (b))
#define OBJ_PAREN (100 + 23)
#define ZERO_ARG() 99

int main(void) {
    int r1 = ADD(10, 32);
    int r2 = ADD   (15, 27); /* whitespace before '(' in invocation is allowed */
    int r3 = OBJ_PAREN;
    int r4 = ZERO_ARG();
    if (r1 != 42) return 1;
    if (r2 != 42) return 2;
    if (r3 != 123) return 3;
    if (r4 != 99) return 4;
    return 0;
}
