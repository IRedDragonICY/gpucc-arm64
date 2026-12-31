#include <pthread.h>
#include <stdatomic.h>

pthread_mutex_t g_mtx = PTHREAD_MUTEX_INITIALIZER;
int g_locked_sum = 0;
_Atomic int g_atomic_sum = 0;

void *thread_body(void *arg) {
    int n = *(int *)arg;
    for (int i = 0; i < n; i++) {
        pthread_mutex_lock(&g_mtx);
        g_locked_sum += 1;
        pthread_mutex_unlock(&g_mtx);
        atomic_fetch_add(&g_atomic_sum, 2);
    }
    return 0;
}
