// FLAGS: -std=c11 -pthread
// Multi-threaded TLS isolation test: 4 concurrent pthreads mutate shared _Thread_local globals.

#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>

enum { NUM_THREADS = 4 };

_Thread_local int tls_init = 777;
_Thread_local long tls_bss;
static _Thread_local int tls_arr[2] = { 11, 22 };

static _Atomic(int) g_phase1 = 0;
static _Atomic(int) g_phase2 = 0;
static _Atomic(int) g_errors = 0;

static int get_block_tls(int add) {
    static _Thread_local int blk = 50;
    blk += add;
    return blk;
}

static void *tls_worker(void *arg) {
    int tid = (int)(intptr_t)arg;

    // 1. Every thread must start with the exact initial values
    if (tls_init != 777 || tls_bss != 0L || tls_arr[0] != 11 || tls_arr[1] != 22) {
        atomic_fetch_add(&g_errors, 1);
    }
    if (get_block_tls(0) != 50) {
        atomic_fetch_add(&g_errors, 1);
    }

    // Barrier 1: all 4 threads simultaneously active
    atomic_fetch_add(&g_phase1, 1);
    while (atomic_load_explicit(&g_phase1, memory_order_acquire) < NUM_THREADS) {
    }

    // 2. Each thread mutates its own TLS variables with unique values
    tls_init = 1000 + tid * 100;
    tls_bss = (long)(tid + 1) * 12345L;
    tls_arr[0] = tid * 10 + 1;
    tls_arr[1] = tid * 10 + 2;
    int bval = get_block_tls(tid + 1);
    if (bval != 50 + tid + 1) {
        atomic_fetch_add(&g_errors, 1);
    }

    // Barrier 2: all 4 threads have finished mutating before any thread exits
    atomic_fetch_add(&g_phase2, 1);
    while (atomic_load_explicit(&g_phase2, memory_order_acquire) < NUM_THREADS) {
    }

    // 3. Verify complete isolation: no sibling overwrote this thread's TLS
    if (tls_init != 1000 + tid * 100) atomic_fetch_add(&g_errors, 1);
    if (tls_bss != (long)(tid + 1) * 12345L) atomic_fetch_add(&g_errors, 1);
    if (tls_arr[0] != tid * 10 + 1 || tls_arr[1] != tid * 10 + 2) atomic_fetch_add(&g_errors, 1);
    if (get_block_tls(0) != 50 + tid + 1) atomic_fetch_add(&g_errors, 1);

    return NULL;
}

int main(void) {
    // Mutate main thread's TLS before spawning workers
    tls_init = 5555;
    tls_bss = 9999L;
    if (get_block_tls(7) != 57) return 1;

    pthread_t threads[NUM_THREADS];
    for (int i = 0; i < NUM_THREADS; ++i) {
        if (pthread_create(&threads[i], NULL, tls_worker, (void *)(intptr_t)i) != 0) return 2;
    }
    for (int i = 0; i < NUM_THREADS; ++i) {
        if (pthread_join(threads[i], NULL) != 0) return 3;
    }

    if (atomic_load(&g_errors) != 0) return 4;
    // Main thread TLS must remain completely untouched
    if (tls_init != 5555 || tls_bss != 9999L) return 5;
    if (tls_arr[0] != 11 || tls_arr[1] != 22) return 6;
    if (get_block_tls(0) != 57) return 7;
    return 0;
}
