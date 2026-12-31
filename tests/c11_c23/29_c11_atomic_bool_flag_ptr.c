// FLAGS: -std=c11
// atomic_bool, atomic_flag, and _Atomic(int *) pointer arithmetic scaling.

#include <stdatomic.h>
#include <stdbool.h>

static atomic_flag g_flag = ATOMIC_FLAG_INIT;

int main(void) {
    // atomic_bool
    atomic_bool ab = false;
    if (atomic_load(&ab) != false) return 1;
    if (atomic_exchange(&ab, true) != false) return 2;
    if (atomic_load(&ab) != true) return 3;

    // atomic_flag
    if (atomic_flag_test_and_set(&g_flag) != false) return 4;
    if (atomic_flag_test_and_set_explicit(&g_flag, memory_order_acquire) != true) return 5;
    atomic_flag_clear_explicit(&g_flag, memory_order_release);
    if (atomic_flag_test_and_set(&g_flag) != false) return 6;
    atomic_flag_clear(&g_flag);

    // _Atomic(int *) pointer arithmetic scales by sizeof(int)
    int arr[10] = { 0, 10, 20, 30, 40, 50, 60, 70, 80, 90 };
    _Atomic(int *) ap = &arr[1];

    ap++;
    if (atomic_load(&ap) != &arr[2] || *atomic_load(&ap) != 20) return 7;
    ++ap;
    if (atomic_load(&ap) != &arr[3] || *atomic_load(&ap) != 30) return 8;
    ap--;
    if (atomic_load(&ap) != &arr[2]) return 9;
    --ap;
    if (atomic_load(&ap) != &arr[1]) return 10;

#if !(defined(__GNUC__) && !defined(__clang__) && __GNUC__ <= 13)
    // GCC <= 13 has PR64843 where atomic_fetch_add on pointer doesn't scale by sizeof(*p);
    // Clang and ISO C11 (and gpucc) scale by sizeof(int).
    int *oldp = atomic_fetch_add(&ap, 3);
    if (oldp != &arr[1] || atomic_load(&ap) != &arr[4]) return 11;
    oldp = atomic_fetch_sub(&ap, 2);
    if (oldp != &arr[4] || atomic_load(&ap) != &arr[2]) return 12;
#else
    atomic_store(&ap, &arr[2]);
#endif

    int *prev = atomic_exchange(&ap, &arr[6]);
    if (prev != &arr[2] || atomic_load(&ap) != &arr[6]) return 13;

    int *exp = &arr[6];
    if (!atomic_compare_exchange_strong(&ap, &exp, &arr[8])) return 14;
    if (*atomic_load(&ap) != 80) return 15;
    return 0;
}
