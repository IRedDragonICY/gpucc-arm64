// FLAGS: -std=c11
// atomic_compare_exchange_strong / weak (and _explicit) verifying expected update on failure.

#include <stdatomic.h>
#include <stdbool.h>

int main(void) {
    _Atomic(int) a = 50;
    int expected = 50;

    // Strong CAS success
    bool ok = atomic_compare_exchange_strong(&a, &expected, 75);
    if (!ok || expected != 50 || atomic_load(&a) != 75) return 1;

    // Strong CAS failure MUST update expected to current value (75)
    expected = 10;
    ok = atomic_compare_exchange_strong(&a, &expected, 999);
    if (ok || expected != 75 || atomic_load(&a) != 75) return 2;

    // Explicit strong CAS success using updated expected
    ok = atomic_compare_exchange_strong_explicit(
        &a, &expected, 120, memory_order_acq_rel, memory_order_acquire);
    if (!ok || atomic_load(&a) != 120) return 3;

    // Weak CAS failure updates expected
    expected = 0;
    ok = atomic_compare_exchange_weak(&a, &expected, 200);
    if (ok || expected != 120 || atomic_load(&a) != 120) return 4;

    // Weak CAS retry loop succeeds
    expected = 120;
    int tries = 0;
    while (!atomic_compare_exchange_weak_explicit(
               &a, &expected, 300, memory_order_release, memory_order_relaxed)) {
        if (++tries > 1000) return 5;
    }
    if (atomic_load(&a) != 300) return 6;

    // 64-bit CAS
    _Atomic(long long) b = -100000000000LL;
    long long exp64 = 123LL;
    if (atomic_compare_exchange_strong(&b, &exp64, 0LL)) return 7;
    if (exp64 != -100000000000LL) return 8;
    if (!atomic_compare_exchange_strong(&b, &exp64, 200000000000LL)) return 9;
    if (atomic_load(&b) != 200000000000LL) return 10;
    return 0;
}
