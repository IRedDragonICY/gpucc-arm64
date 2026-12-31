extern _Thread_local int tls_init_a;
extern _Thread_local int tls_zero_a;
extern _Thread_local long tls_init_b;
extern int tls_a_read_and_bump(int d);
extern long tls_b_check(void);

int main(void) {
    if (tls_init_a != 12345) return 1;
    if (tls_zero_a != 0) return 2;
    if (tls_init_b != -987654321L) return 3;
    int r = tls_a_read_and_bump(55);
    /* tls_init_a=12346, tls_zero_a=55 => r=12401 */
    if (r != 12401) return 4;
    /* tls_local_b = 77 + 55 = 132 */
    long b = tls_b_check();
    if (b != 12346L + 132L - 987654321L) return 5;
    return 0;
}
