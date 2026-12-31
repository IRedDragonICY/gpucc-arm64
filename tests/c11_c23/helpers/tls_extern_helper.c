// Helper TU for 36_c11_thread_local_extern.c
_Thread_local int ext_tls_init = 888;
_Thread_local int ext_tls_zero;

int helper_bump_ext_tls(int d) {
    ext_tls_init += d;
    ext_tls_zero += d * 2;
    return ext_tls_init + ext_tls_zero;
}
