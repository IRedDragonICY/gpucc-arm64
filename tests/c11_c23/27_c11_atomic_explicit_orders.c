// FLAGS: -std=c11
// _Atomic *_explicit memory order variants + atomic_thread_fence & atomic_signal_fence.

#include <stdatomic.h>

int main(void) {
    _Atomic(unsigned int) v = 0;

    atomic_store_explicit(&v, 100u, memory_order_relaxed);
    if (atomic_load_explicit(&v, memory_order_acquire) != 100u) return 1;

    atomic_store_explicit(&v, 200u, memory_order_release);
    if (atomic_load_explicit(&v, memory_order_seq_cst) != 200u) return 2;

    if (atomic_exchange_explicit(&v, 0x10u, memory_order_acq_rel) != 200u) return 3;
    if (atomic_fetch_add_explicit(&v, 5u, memory_order_relaxed) != 0x10u) return 4;
    if (atomic_fetch_sub_explicit(&v, 1u, memory_order_release) != 0x15u) return 5;
    if (atomic_fetch_or_explicit(&v, 0x80u, memory_order_acquire) != 0x14u) return 6;
    if (atomic_fetch_and_explicit(&v, 0x90u, memory_order_acq_rel) != 0x94u) return 7;
    if (atomic_fetch_xor_explicit(&v, 0x10u, memory_order_seq_cst) != 0x90u) return 8;
    if (atomic_load_explicit(&v, memory_order_relaxed) != 0x80u) return 9;

    atomic_thread_fence(memory_order_acquire);
    atomic_thread_fence(memory_order_release);
    atomic_thread_fence(memory_order_acq_rel);
    atomic_thread_fence(memory_order_seq_cst);
    atomic_signal_fence(memory_order_seq_cst);
    return 0;
}
