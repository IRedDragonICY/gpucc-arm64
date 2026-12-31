/* C99 6.10.3.4: Mutual indirect recursion A -> B -> A stops cleanly */
static int A = 100;
static int B = 200;
static int F(int x) { return x; }

#define A (B + 1)
#define B (A + 2)

#define F(x) (G(x) + 10)
#define G(x) (F(x) + 20)

int main(void) {
    int r1 = A;     /* ((A + 2) + 1) -> 103 */
    int r2 = B;     /* ((B + 1) + 2) -> 203 */
    int r3 = F(5);  /* ((F(5) + 20) + 10) -> 35 */
    if (r1 != 103) return 1;
    if (r2 != 203) return 2;
    if (r3 != 35) return 3;
    return 0;
}
