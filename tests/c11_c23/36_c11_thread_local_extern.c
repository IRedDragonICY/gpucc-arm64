// FLAGS: -std=c11 -pthread
// EXTRA_SOURCES: helpers/tls_extern_helper.c
// Cross-TU extern _Thread_local variable definition & access across translation units.

#include <pthread.h>
#include <stdatomic.h>

extern _Thread_local int ext_tls_init;
extern _Thread_local int ext_tls_zero;
int helper_bump_ext_tls(int d);

static _Atomic(int) g_bad = 0;

static void *thr_fn(void *arg) {
    (void)arg;
    if (ext_tls_init != 888 || ext_tls_zero != 0) {
        atomic_fetch_add(&g_bad, 1);
    }
    int r = helper_bump_ext_tls(10);
    if (r != 918 || ext_tls_init != 898 || ext_tls_zero != 20) {
        atomic_fetch_add(&g_bad, 1);
    }
    return NULL;
}

int main(void) {
    if (ext_tls_init != 888 || ext_tls_zero != 0) return 1;
    ext_tls_init = 100;
    ext_tls_zero = 5;

    pthread_t t1, t2;
    if (pthread_create(&t1, NULL, thr_fn, NULL) != 0) return 2;
    if (pthread_create(&t2, NULL, thr_fn, NULL) != 0) return 3;
    pthread_join(t1, NULL);
    pthread_join(t2, NULL);

    if (atomic_load(&g_bad) != 0) return 4;
    if (ext_tls_init != 100 || ext_tls_zero != 5) return 5;
    if (helper_bump_ext_tls(1) != 108) return 6;
    return 0;
}
