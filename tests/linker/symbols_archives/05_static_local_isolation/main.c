extern int run_tu1(int x);
extern int run_tu2(int x);
extern int run_tu3(int x);

int main(void) {
    /* tu1: 4 + 11 + 2 = 17
       tu2: 8 + 105 + 10 = 123
       tu3: 12 + 1020 + 30 = 1062 */
    if (run_tu1(4) != 17) return 1;
    if (run_tu2(4) != 123) return 2;
    if (run_tu3(4) != 1062) return 3;
    /* Second round confirms independent state */
    if (run_tu1(0) != 16) return 4;
    if (run_tu2(0) != 130) return 5;
    if (run_tu3(0) != 1100) return 6;
    return 0;
}
