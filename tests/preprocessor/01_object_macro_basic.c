/* C99 6.10.3: Basic object-like macros, chaining, precedence */
#define A 10
#define B 20
#define SUM_UNPAREN A + B
#define SUM_PAREN (A + B)
#define CHAIN_1 7
#define CHAIN_2 CHAIN_1
#define CHAIN_3 (CHAIN_2 * 6)
#define EMPTY_OBJ

int main(void) {
    int EMPTY_OBJ x = SUM_UNPAREN * 2; /* 10 + 20 * 2 = 50 */
    int y = SUM_PAREN * 2;             /* (10 + 20) * 2 = 60 */
    int z = CHAIN_3;                   /* 42 */
    if (x != 50) return 1;
    if (y != 60) return 2;
    if (z != 42) return 3;
    return 0;
}
