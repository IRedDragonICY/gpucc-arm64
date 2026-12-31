_Thread_local int tls_init_a = 12345;
_Thread_local int tls_zero_a;
_Thread_local long tls_init_b = -987654321L;

int tls_a_read_and_bump(int d) {
    tls_zero_a += d;
    tls_init_a += 1;
    return tls_init_a + tls_zero_a;
}
