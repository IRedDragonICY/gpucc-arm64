extern _Thread_local int tls_init_a;
extern _Thread_local int tls_zero_a;
extern _Thread_local long tls_init_b;
_Thread_local int tls_local_b = 77;

long tls_b_check(void) {
    tls_local_b += tls_zero_a;
    return (long)tls_init_a + (long)tls_local_b + tls_init_b;
}
