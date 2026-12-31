// FLAGS: -std=c23 -pthread
// C23 thread_local keyword without <threads.h>, with multi-threaded isolation.

#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>

struct TlsRec {
    int id;
    int val;
};

thread_local struct TlsRec g_rec = { -1, 321 };
static _Atomic(int) g_sync = 0;
static _Atomic(int) g_fail = 0;

static void *run_thr(void *arg) {
    int k = (int)(intptr_t)arg;
    if (g_rec.id != -1 || g_rec.val != 321) {
        atomic_fetch_add(&g_fail, 1);
    }
    g_rec.id = k;
    g_rec.val = k * 77;
    atomic_fetch_add(&g_sync, 1);
    while (atomic_load(&g_sync) < 3) {
    }
    if (g_rec.id != k || g_rec.val != k * 77) {
        atomic_fetch_add(&g_fail, 1);
    }
    return nullptr;
}

int main(void) {
    pthread_t t[3];
    for (int i = 0; i < 3; ++i) {
        if (pthread_create(&t[i], nullptr, run_thr, (void *)(intptr_t)(i + 1)) != 0) return 1;
    }
    for (int i = 0; i < 3; ++i) {
        if (pthread_join(t[i], nullptr) != 0) return 2;
    }
    if (atomic_load(&g_fail) != 0) return 3;
    if (g_rec.id != -1 || g_rec.val != 321) return 4;
    return 0;
}
