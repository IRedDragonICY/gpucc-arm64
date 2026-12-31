// FLAGS: -std=c11
// _Atomic(T) and _Atomic T basic init, load, store, exchange, and direct assignment/read.

#include <stdatomic.h>

static _Atomic(int) g_ai = 10;
static _Atomic long g_al = 200L;

int main(void) {
    _Atomic(int) a;
    atomic_init(&a, 42);
    if (atomic_load(&a) != 42) return 1;

    atomic_store(&a, 99);
    if (a != 99) return 2;

    int prev = atomic_exchange(&a, -17);
    if (prev != 99 || atomic_load(&a) != -17) return 3;

    a = 55;
    if (atomic_load(&a) != 55) return 4;

    _Atomic unsigned long long ull = 0x123456789ABCDEF0ULL;
    unsigned long long old_ull = atomic_exchange(&ull, 0xFEDCBA9876543210ULL);
    if (old_ull != 0x123456789ABCDEF0ULL) return 5;
    if (atomic_load(&ull) != 0xFEDCBA9876543210ULL) return 6;

    if (atomic_load(&g_ai) != 10 || atomic_load(&g_al) != 200L) return 7;
    atomic_store(&g_ai, 123);
    atomic_store(&g_al, -456L);
    if (g_ai != 123 || g_al != -456L) return 8;
    return 0;
}
