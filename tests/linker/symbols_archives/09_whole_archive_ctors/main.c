static int g_sum = 0;
static int g_cnt = 0;

void register_item(int v) {
    g_sum += v;
    g_cnt += 1;
}

int main(void) {
    if (g_cnt != 2) return 1;
    if (g_sum != 35) return 2;
    return 0;
}
