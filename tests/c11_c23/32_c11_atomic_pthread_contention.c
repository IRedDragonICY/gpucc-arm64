// FLAGS: -std=c11 -pthread
// Multi-threaded hardware atomicity test: 4 pthreads x 25,000 updates via fetch_add, CAS, and atomic_flag spinlock.

#include <pthread.h>
#include <stdatomic.h>

enum {
    NUM_THREADS = 4,
    ITERS_PER_THREAD = 25000,
    EXPECTED_TOTAL = NUM_THREADS * ITERS_PER_THREAD
};

static _Atomic(int) g_fetch_add_cnt = 0;
static _Atomic(long long) g_cas_cnt = 0;
static atomic_flag g_spinlock = ATOMIC_FLAG_INIT;
static int g_locked_cnt = 0;
static _Atomic(int) g_ready = 0;

static void *worker(void *arg) {
    (void)arg;
    // Synchronize all 4 threads so they contend simultaneously
    atomic_fetch_add(&g_ready, 1);
    while (atomic_load_explicit(&g_ready, memory_order_acquire) < NUM_THREADS) {
    }

    for (int i = 0; i < ITERS_PER_THREAD; ++i) {
        atomic_fetch_add_explicit(&g_fetch_add_cnt, 1, memory_order_relaxed);

        long long cur = atomic_load_explicit(&g_cas_cnt, memory_order_relaxed);
        while (!atomic_compare_exchange_weak_explicit(
                   &g_cas_cnt, &cur, cur + 1,
                   memory_order_acq_rel, memory_order_relaxed)) {
        }

        while (atomic_flag_test_and_set_explicit(&g_spinlock, memory_order_acquire)) {
        }
        g_locked_cnt += 1;
        atomic_flag_clear_explicit(&g_spinlock, memory_order_release);
    }
    return NULL;
}

int main(void) {
    pthread_t threads[NUM_THREADS];
    for (int i = 0; i < NUM_THREADS; ++i) {
        if (pthread_create(&threads[i], NULL, worker, NULL) != 0) return 1;
    }
    for (int i = 0; i < NUM_THREADS; ++i) {
        if (pthread_join(threads[i], NULL) != 0) return 2;
    }

    if (atomic_load(&g_fetch_add_cnt) != EXPECTED_TOTAL) return 3;
    if (atomic_load(&g_cas_cnt) != EXPECTED_TOTAL) return 4;
    if (g_locked_cnt != EXPECTED_TOTAL) return 5;
    return 0;
}
