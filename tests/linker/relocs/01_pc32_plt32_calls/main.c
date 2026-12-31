extern int a_entry(int x);
extern int g_a;
extern int g_b;

int main(void) {
    /* x=7 => g_a becomes 17
       c_mul(17, 2) = 34 - 5 = 29
       b_add(17, 25) = 17 + 25 + 29 = 71
       c_mul(7, 3) = 21 - 5 = 16
       a_entry(7) = 87 */
    int r1 = a_entry(7);
    if (r1 != 87) return 1;
    if (g_a != 17) return 2;
    g_b = 40;
    /* x=3 => g_a becomes 20
       c_mul(20, 2) = 40 - 8 = 32
       b_add(20, 40) = 20 + 40 + 32 = 92
       c_mul(3, 3) = 9 - 8 = 1
       a_entry(3) = 93 */
    int r2 = a_entry(3);
    if (r2 != 93) return 3;
    return 0;
}
