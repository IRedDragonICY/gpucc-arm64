// FLAGS: -std=c11 -pthread
// Two-thread C11 `_Atomic` seq_cst RMW + CAS spinlock protecting non-atomic shared struct state.
// Catches illegal LICM hoisting or DSE across atomic acquire/release critical sections!
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>

enum { ITERS = 4000 };

struct SharedBank {
    int64_t acct_a;
    int64_t acct_b;
    int64_t transfers;
};

static _Atomic(int) g_lock = 0;
static _Atomic(int64_t) g_seq_sum = 0;
static struct SharedBank g_bank = {100000LL, 100000LL, 0LL};

static void lock_acquire(void) {
    int expected = 0;
    while (!atomic_compare_exchange_weak_explicit(
               &g_lock, &expected, 1,
               memory_order_acquire, memory_order_relaxed)) {
        expected = 0;
    }
}

static void lock_release(void) {
    atomic_store_explicit(&g_lock, 0, memory_order_release);
}

static void *worker_fn(void *arg) {
    int dir = *(const int *)arg;
    for (int i = 0; i < ITERS; ++i) {
        atomic_fetch_add_explicit(&g_seq_sum, 3, memory_order_seq_cst);

        lock_acquire();
        int64_t delta = (dir > 0) ? 7LL : -7LL;
        g_bank.acct_a += delta;
        g_bank.acct_b -= delta;
        g_bank.transfers += 1;
        lock_release();
    }
    return NULL;
}

int main(void) {
    int d1 = 1, d2 = -1;
    pthread_t t1, t2;
    if (pthread_create(&t1, NULL, worker_fn, &d1) != 0) return 1;
    if (pthread_create(&t2, NULL, worker_fn, &d2) != 0) return 2;
    pthread_join(t1, NULL);
    pthread_join(t2, NULL);

    int64_t seq = atomic_load(&g_seq_sum);
    if (seq != (int64_t)(2 * ITERS * 3)) {
        printf("FAIL 08_atomic_seq_cst_rmw_threads seq=%lld\n", (long long)seq);
        return 3;
    }
    if (g_bank.acct_a != 100000LL || g_bank.acct_b != 100000LL ||
        g_bank.transfers != (int64_t)(2 * ITERS)) {
        printf("FAIL 08_atomic_seq_cst_rmw_threads bank={%lld,%lld,%lld}\n",
               (long long)g_bank.acct_a, (long long)g_bank.acct_b, (long long)g_bank.transfers);
        return 4;
    }

    uint64_t cks = (uint64_t)seq ^ ((uint64_t)g_bank.acct_a << 12) ^ ((uint64_t)g_bank.transfers << 32);
    printf("OK 08_atomic_seq_cst_rmw_threads checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
