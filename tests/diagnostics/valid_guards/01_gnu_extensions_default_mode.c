// Positive guard: GNU C extensions in default mode (must compile with exit 0)
struct Empty {};

struct Hdr {
    int len;
    char data[0];
};

void *gnu_void_ptr_arith(void *p) {
    return p + 1;
}

int gnu_extensions_test(int x) {
    struct Empty e;
    (void)e;

    int stmt_val = ({
        int t = 3;
        t + x;
    });

    __typeof__(stmt_val) doubled = stmt_val * 2;

    int arr[6] = { [0 ... 3] = 1, [4] = 2, [5] = 3 };

    int r = 0;
    switch (x) {
    case 1 ... 3:
        r = 10;
        break;
    default:
        r = 20;
        break;
    }

    return doubled + arr[2] + r + (int)sizeof(struct Hdr);
}
