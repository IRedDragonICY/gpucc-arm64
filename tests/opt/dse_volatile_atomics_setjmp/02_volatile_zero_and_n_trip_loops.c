// `volatile` loads and stores inside 0-trip and N-trip loops:
// LICM must NEVER hoist a `volatile` dereference out of a 0-trip loop (`vp == NULL` when `n == 0`!),
// nor sink/collapse N loop-body volatile stores into a single post-loop store!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t volatile_loop_load_store(volatile int *vp, volatile int *sink, int n) {
    int64_t acc = 99;
    for (int i = 0; i < n; ++i) {
        int cur = *vp;
        *sink = cur + i;
        *vp = cur + 2;
        acc += (int64_t)(*sink);
    }
    return acc;
}

int main(void) {
    int zero = g_seed - 1;

    // 0-trip loop with NULL volatile pointers: hoisting `*vp` before `i < n` crashes with SIGSEGV!
    int64_t r0 = volatile_loop_load_store(NULL, NULL, zero);
    if (r0 != 99) {
        printf("FAIL 02_volatile_zero_and_n_trip_loops r0=%lld\n", (long long)r0);
        return 1;
    }

    volatile int cell = 10 * g_seed;
    volatile int sink = 0;
    int64_t rn = volatile_loop_load_store(&cell, &sink, 8 * g_seed);
    // i=0..7: cur = 10 + 2*i; sink = 10 + 3*i; acc = 99 + sum_{i=0..7} (10 + 3*i) = 99 + 80 + 84 = 263
    // cell final = 10 + 16 = 26; sink final = 10 + 21 = 31
    if (rn != 263 || cell != 26 || sink != 31) {
        printf("FAIL 02_volatile_zero_and_n_trip_loops rn=%lld cell=%d sink=%d\n",
               (long long)rn, cell, sink);
        return 2;
    }

    // Aliased volatile pointers (vp == sink!)
    volatile int shared = 5 * g_seed;
    int64_t ra = volatile_loop_load_store(&shared, &shared, 6 * g_seed);
    // Each iter: cur = shared; shared = cur + i; shared = cur + 2 (overwrites cur+i); acc += (cur + 2)!
    // Wait: `*sink = cur + i; *vp = cur + 2; acc += *sink;` -> when sink == vp, *sink reads `cur + 2`!
    // cur sequence: 5, 7, 9, 11, 13, 15 -> *sink reads 7, 9, 11, 13, 15, 17 -> sum = 72 -> 99 + 72 = 171
    if (ra != 171 || shared != 17) {
        printf("FAIL 02_volatile_zero_and_n_trip_loops aliased ra=%lld shared=%d\n",
               (long long)ra, shared);
        return 3;
    }

    uint64_t cks = (uint64_t)r0 ^ ((uint64_t)rn << 12) ^ ((uint64_t)ra << 24);
    printf("OK 02_volatile_zero_and_n_trip_loops checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
