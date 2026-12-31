// FLAGS: -std=c11
// _Generic default placement, nested 2D dispatch, and unevaluated controlling/unselected expressions.

#define PAIR_CODE(a, b) _Generic((a), \
    int: _Generic((b), int: 11, double: 12, default: 10), \
    double: _Generic((b), int: 21, double: 22, default: 20), \
    default: 99)

int main(void) {
    // default in first, middle, and last position
    if (_Generic(3.14, default: 10, int: 20, char: 30) != 10) return 1;
    if (_Generic(3.14, int: 20, default: 11, char: 30) != 11) return 2;
    if (_Generic(3.14, int: 20, char: 30, default: 12) != 12) return 3;
    if (_Generic(42, default: 10, int: 20, char: 30) != 20) return 4;

    // 2D nested dispatch
    if (PAIR_CODE(1, 2) != 11) return 5;
    if (PAIR_CODE(1, 2.0) != 12) return 6;
    if (PAIR_CODE(1.0, 2) != 21) return 7;
    if (PAIR_CODE(1.0, 2.0) != 22) return 8;
    if (PAIR_CODE(1, "s") != 10) return 9;
    if (PAIR_CODE("s", 1) != 99) return 10;

    // Controlling expression and unselected branches must NOT be evaluated
    int side_ctrl = 0;
    int side_unsel = 0;
    int side_sel = 0;
    int res = _Generic(++side_ctrl,
        int: (++side_sel, 77),
        double: (++side_unsel, 88),
        default: (++side_unsel, 99));
    if (res != 77) return 11;
    if (side_ctrl != 0) return 12;
    if (side_unsel != 0) return 13;
    if (side_sel != 1) return 14;
    return 0;
}
