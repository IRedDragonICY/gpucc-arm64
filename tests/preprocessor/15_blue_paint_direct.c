/* C99 6.10.3.4: Direct self-referential macros ("blue paint" non-recursion) */
static int SELF = 10;
static int inc(int x) { return x * 2; }

#define SELF (SELF + 5)
#define inc(x) inc((x) + 1)

int main(void) {
    int a = SELF;      /* expands to (SELF + 5) -> 15 */
    int b = inc(4);    /* expands to inc((4) + 1) -> calls C function inc(5) -> 10 */
    if (a != 15) return 1;
    if (b != 10) return 2;
    return 0;
}
