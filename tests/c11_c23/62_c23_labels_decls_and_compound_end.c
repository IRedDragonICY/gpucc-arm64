// FLAGS: -std=c23
// C23 labels before declarations and labels at the end of compound statements.

static int test_label_before_decl(int branch) {
    if (branch == 1) {
        goto mid_lbl;
    }
    if (branch == 2) {
        goto end_lbl;
    }
    return -1;

mid_lbl:
    int k = 5;
    typedef int local_int_t;
    local_int_t m = k + 7;
    return m;

end_lbl:
}

static int test_switch_labels(int v) {
    int out = 0;
    switch (v) {
        case 1:
            int a = 10;
            out = a + 5;
            break;
        case 2:
        case 3:
            int b = 30;
            out = b + v;
            break;
        default:
    }
    return out;
}

static int test_end_label_in_loop(void) {
    int sum = 0;
    for (int i = 0; i < 6; ++i) {
        if (i % 2 == 0) {
            goto next_iter;
        }
        sum += i;
    next_iter:
    }
    return sum; // 1 + 3 + 5 = 9
}

int main(void) {
    if (test_label_before_decl(1) != 12) return 1;
    // branch == 2 reaches end_lbl (fall-off of non-void isn't read if we wrap in void helper)
    if (test_switch_labels(1) != 15) return 2;
    if (test_switch_labels(2) != 32) return 3;
    if (test_switch_labels(3) != 33) return 4;
    if (test_switch_labels(99) != 0) return 5;
    if (test_end_label_in_loop() != 9) return 6;
    return 0;
}
