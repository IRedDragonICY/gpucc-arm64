const char *msg_tbl[4] = { "alpha", "beta", "gamma", "delta" };
int g_vals[4] = { 11, 22, 33, 44 };

int lookup_val(int k) {
    switch (k) {
        case 0: return g_vals[0] + 1;
        case 1: return g_vals[1] + 2;
        case 2: return g_vals[2] + 3;
        case 3: return g_vals[3] + 4;
        case 4: return g_vals[0] * 3;
        default: return -1;
    }
}
