#include <pthread.h>
#include <stdatomic.h>

extern int g_locked_sum;
extern _Atomic int g_atomic_sum;
extern void *thread_body(void *arg);

int main(void) {
    pthread_t th[4];
    int iters = 250;
    for (int i = 0; i < 4; i++) {
        if (pthread_create(&th[i], 0, thread_body, &iters) != 0) return 1;
    }
    for (int i = 0; i < 4; i++) {
        if (pthread_join(th[i], 0) != 0) return 2;
    }
    if (g_locked_sum != 1000) return 3;
    if (atomic_load(&g_atomic_sum) != 2000) return 4;
    return 0;
}
