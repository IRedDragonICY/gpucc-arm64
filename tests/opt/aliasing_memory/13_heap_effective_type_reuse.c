// Allocated storage (malloc) effective-type transitions (C11 6.5p6):
// Untyped heap buffer written as struct A, read as struct A, then overwritten as struct B.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static volatile int g_seed = 1;

struct PhaseA {
    int64_t key;
    int32_t count;
    int32_t flags;
};

struct PhaseB {
    double   metric;
    uint64_t tag;
};

__attribute__((noinline))
static uint64_t run_heap_reuse(void *arena, int rounds) {
    uint64_t acc = 0;
    for (int r = 0; r < rounds; ++r) {
        struct PhaseA a_init;
        a_init.key = (int64_t)(r * 101 + 7);
        a_init.count = r + 3;
        a_init.flags = 0x55AA ^ r;
        memcpy(arena, &a_init, sizeof(a_init));

        struct PhaseA *ap = (struct PhaseA *)arena;
        ap->key += (int64_t)ap->count * 13;
        acc ^= (uint64_t)ap->key + (uint64_t)(uint32_t)ap->flags;

        struct PhaseB b_init;
        b_init.metric = (double)(r + 1) * 2.5;
        b_init.tag = 0x9000000000000000ULL + (uint64_t)r;
        memcpy(arena, &b_init, sizeof(b_init));

        struct PhaseB *bp = (struct PhaseB *)arena;
        bp->metric += 1.25;
        acc += (uint64_t)(bp->metric * 4.0) ^ bp->tag;
    }
    return acc;
}

int main(void) {
    size_t cap = sizeof(struct PhaseA) > sizeof(struct PhaseB)
                 ? sizeof(struct PhaseA) : sizeof(struct PhaseB);
    void *buf = malloc(cap * 2);
    if (!buf) return 1;

    uint64_t r = run_heap_reuse(buf, 20 * g_seed);
    free(buf);

    if (r == 0) {
        printf("FAIL 13_heap_effective_type_reuse zero checksum\n");
        return 2;
    }
    printf("OK 13_heap_effective_type_reuse checksum=0x%016llx\n", (unsigned long long)r);
    return 0;
}
