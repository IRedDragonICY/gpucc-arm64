// FLAGS: -std=c11 -pthread
// C11 `_Atomic` acquire/release two-thread message passing:
// Non-atomic stores to `g_payload[0..7]` BEFORE `atomic_store_explicit(&g_state, 1, memory_order_release)`
// MUST NOT be eliminated by DSE, hoisted by LICM, or sunk past the release store!
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>

enum { ROUNDS = 1500 };

static int64_t g_payload[8];
static _Atomic(int) g_state = 0; // 0 = producer turn, 1 = consumer turn
static uint64_t g_consumer_cks = 0;
static int g_consumer_err = 0;

static void *producer_fn(void *arg) {
    (void)arg;
    for (int r = 1; r <= ROUNDS; ++r) {
        while (atomic_load_explicit(&g_state, memory_order_acquire) != 0) {
        }
        // Overwrite payload twice to ensure final pre-release values are visible (and not stale)
        for (int k = 0; k < 8; ++k) {
            g_payload[k] = -999;
            g_payload[k] = (int64_t)r * 31LL + (int64_t)(k * 7);
        }
        atomic_store_explicit(&g_state, 1, memory_order_release);
    }
    return NULL;
}

static void *consumer_fn(void *arg) {
    (void)arg;
    uint64_t acc = 0;
    for (int r = 1; r <= ROUNDS; ++r) {
        while (atomic_load_explicit(&g_state, memory_order_acquire) != 1) {
        }
        for (int k = 0; k < 8; ++k) {
            int64_t v = g_payload[k];
            int64_t exp = (int64_t)r * 31LL + (int64_t)(k * 7);
            if (v != exp) {
                g_consumer_err = r;
            }
            acc = acc * 131ULL + (uint64_t)v;
        }
        atomic_store_explicit(&g_state, 0, memory_order_release);
    }
    g_consumer_cks = acc;
    return NULL;
}

int main(void) {
    pthread_t tp, tc;
    if (pthread_create(&tp, NULL, producer_fn, NULL) != 0) return 1;
    if (pthread_create(&tc, NULL, consumer_fn, NULL) != 0) return 2;
    pthread_join(tp, NULL);
    pthread_join(tc, NULL);

    if (g_consumer_err != 0) {
        printf("FAIL 07_atomic_acq_rel_message_passing round=%d\n", g_consumer_err);
        return 3;
    }

    uint64_t exp_cks = 0;
    for (int r = 1; r <= ROUNDS; ++r) {
        for (int k = 0; k < 8; ++k) {
            exp_cks = exp_cks * 131ULL + (uint64_t)((int64_t)r * 31LL + (int64_t)(k * 7));
        }
    }
    if (g_consumer_cks != exp_cks) {
        printf("FAIL 07_atomic_acq_rel_message_passing cks mismatch\n");
        return 4;
    }

    printf("OK 07_atomic_acq_rel_message_passing checksum=0x%016llx\n",
           (unsigned long long)g_consumer_cks);
    return 0;
}
