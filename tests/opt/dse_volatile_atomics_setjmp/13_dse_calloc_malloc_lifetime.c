// Heap (`calloc` / `malloc`) zero-init and store-before-escape DSE boundaries.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static volatile int g_seed = 1;

struct HeapPacket {
    int64_t slots[6];
    int32_t tag;
    int32_t valid;
};

__attribute__((noinline))
static struct HeapPacket *make_packet(int seed) {
    struct HeapPacket *p = (struct HeapPacket *)calloc(1, sizeof(struct HeapPacket));
    if (!p) return NULL;
    // Only populate odd slots; even slots MUST remain zero from calloc!
    p->slots[1] = 111LL * seed;
    p->slots[3] = 333LL * seed;
    p->slots[5] = 555LL * seed;
    p->tag = 42;
    p->valid = 1;
    return p;
}

__attribute__((noinline))
static int64_t update_and_sum_packet(struct HeapPacket *p) {
    p->slots[1] = 999LL; // overwrites 111
    int64_t sum = 0;
    for (int i = 0; i < 6; ++i) {
        sum += p->slots[i] * (int64_t)(i + 1);
    }
    return sum + p->tag;
}

int main(void) {
    struct HeapPacket *pkt = make_packet(g_seed);
    if (!pkt) return 1;
    if (pkt->slots[0] != 0 || pkt->slots[2] != 0 || pkt->slots[4] != 0 || pkt->valid != 1) {
        free(pkt);
        printf("FAIL 13_dse_calloc_malloc_lifetime calloc zero lost\n");
        return 2;
    }

    int64_t got = update_and_sum_packet(pkt);
    free(pkt);

    // slots = {0, 999, 0, 333, 0, 555} -> 999*2 + 333*4 + 555*6 + 42 = 1998 + 1332 + 3330 + 42 = 6702
    if (got != 6702LL) {
        printf("FAIL 13_dse_calloc_malloc_lifetime got=%lld exp=6702\n", (long long)got);
        return 3;
    }

    printf("OK 13_dse_calloc_malloc_lifetime checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
