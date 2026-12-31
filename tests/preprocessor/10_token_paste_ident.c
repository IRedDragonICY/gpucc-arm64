/* C99 6.10.3.3: '##' token pasting for identifiers and chained pastes */
#define CAT(a, b) a ## b
#define CAT3(a, b, c) a ## b ## c

static int CAT(fn_, 1)(int x) { return x + 10; }
static int CAT3(fn, _, 2)(int x) { return x * 3; }

int main(void) {
    int CAT(var_, alpha) = 15;
    int CAT3(v, _, 99) = 27;
    if (var_alpha + v_99 != 42) return 1;
    if (fn_1(5) != 15) return 2;
    if (fn_2(7) != 21) return 3;
    return 0;
}
