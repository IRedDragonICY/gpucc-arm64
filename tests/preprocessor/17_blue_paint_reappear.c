/* C99 6.10.3.4: Blue paint applies only within the expansion, not separate args/calls */
#define ID(x) (x)
#define WRAP(x) (ID(x) + 1)
#define SELF_ARG(x) (x + 2)

int main(void) {
    /* Nested call of same macro in its own argument MUST expand during arg prescan */
    int a = ID(ID(ID(42)));
    int b = SELF_ARG(SELF_ARG(10)); /* (10 + 2) + 2 = 14 */
    int c = WRAP(WRAP(5));          /* ((5 + 1) + 1) = 7 */
    if (a != 42) return 1;
    if (b != 14) return 2;
    if (c != 7) return 3;
    return 0;
}
