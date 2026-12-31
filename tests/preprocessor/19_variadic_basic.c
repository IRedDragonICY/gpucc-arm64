/* C99 6.10.3: Variadic macros (__VA_ARGS__) with 0 and >0 fixed parameters */
static int sum4(int a, int b, int c, int d) { return a + b + c + d; }

#define CALL_ALL(...) sum4(__VA_ARGS__)
#define CALL_ONE(first, ...) sum4(first, __VA_ARGS__)
#define FWD(...) CALL_ALL(__VA_ARGS__)

int main(void) {
    if (CALL_ALL(1, 2, 3, 4) != 10) return 1;
    if (CALL_ONE(10, 20, 30, 40) != 100) return 2;
    if (FWD(5, 6, 7, 8) != 26) return 3;
    return 0;
}
