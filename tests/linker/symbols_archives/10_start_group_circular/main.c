extern int a1(int x);

int main(void) {
    /* a1(5) -> b1(6) -> a2(9) -> b2(18) -> 118 */
    return a1(5) == 118 ? 0 : 1;
}
