extern int b_add(int x, int y);
extern int c_mul(int x, int y);
extern int g_b;
int g_a = 10;

int a_entry(int x) {
    g_a += x;
    return b_add(g_a, g_b) + c_mul(x, 3);
}
