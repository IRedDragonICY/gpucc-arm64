// FLAGS: -std=c99 -pedantic-errors
// Positive guard: valid C99 control flow, variable shadowing, forward goto, enum switch

enum Mode {
    MODE_NEG = -1,
    MODE_ZERO = 0,
    MODE_ONE = 1
};

int test_control_flow_and_scopes(int n, enum Mode m) {
    int x = 1;
    int acc = 0;

    {
        double x = 2.0;
        acc += (int)x;
    }

    if (n < 0) {
        goto done;
    }

    for (int i = 0; i < n; i++) {
        if (i == 2) {
            continue;
        }
        switch (m) {
        case -1:
            acc += 10;
            break;
        case MODE_ZERO:
            acc += 20;
            break;
        case MODE_ONE:
            acc += 30;
            break;
        default:
            acc += 1;
            break;
        }
        if (acc > 100) {
            break;
        }
    }

done:
    return acc + x;
}
