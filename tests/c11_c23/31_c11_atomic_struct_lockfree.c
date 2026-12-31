// FLAGS: -std=c11
// _Atomic of small 8-byte struct: atomic_load, atomic_store, atomic_exchange, CAS, atomic_is_lock_free.

#include <stdatomic.h>

struct Pair {
    int a;
    int b;
};

int main(void) {
    _Atomic(struct Pair) ap;
    struct Pair init = { 11, 22 };
    atomic_init(&ap, init);

    struct Pair cur = atomic_load(&ap);
    if (cur.a != 11 || cur.b != 22) return 1;

    struct Pair next = { 33, 44 };
    struct Pair old = atomic_exchange(&ap, next);
    if (old.a != 11 || old.b != 22) return 2;

    cur = atomic_load(&ap);
    if (cur.a != 33 || cur.b != 44) return 3;

    struct Pair wrong = { 1, 2 };
    struct Pair target = { 55, 66 };
    if (atomic_compare_exchange_strong(&ap, &wrong, target)) return 4;
    if (wrong.a != 33 || wrong.b != 44) return 5;

    if (!atomic_compare_exchange_strong(&ap, &wrong, target)) return 6;
    cur = atomic_load(&ap);
    if (cur.a != 55 || cur.b != 66) return 7;

    _Atomic(int) ai = 0;
    if (!atomic_is_lock_free(&ai)) return 8;
    return 0;
}
