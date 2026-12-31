// FLAGS: -std=c23
// C23 empty {} zero-initialization of runtime Variable Length Arrays (VLAs).

struct Item {
    int k;
    long long v;
};

static void dirty_stack(void) {
    volatile unsigned char junk[256];
    for (int i = 0; i < 256; ++i) {
        junk[i] = 0xA5;
    }
}

static int check_vla_zero(int n, int cols) {
    int vla[n] = {};
    for (int i = 0; i < n; ++i) {
        if (vla[i] != 0) return 1;
    }

    int mat[n][cols] = {};
    for (int i = 0; i < n; ++i) {
        for (int j = 0; j < cols; ++j) {
            if (mat[i][j] != 0) return 2;
        }
    }

    struct Item items[n] = {};
    for (int i = 0; i < n; ++i) {
        if (items[i].k != 0 || items[i].v != 0) return 3;
    }
    return 0;
}

int main(void) {
    dirty_stack();
    if (check_vla_zero(7, 5) != 0) return 1;
    dirty_stack();
    if (check_vla_zero(1, 1) != 0) return 2;
    return 0;
}
