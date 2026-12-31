extern int c_mul(int x, int y);
extern int g_a;
int g_b = 25;

int b_add(int x, int y) {
    return x + y + c_mul(g_a, 2);
}
