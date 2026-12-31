// FLAGS: -std=c11
// C11 `_Atomic` RMW operations across 8/16/32/64-bit widths + `atomic_thread_fence` inside loops.
// Verifies atomic RMW return-old-value vs compound-assignment return-new-value semantics under opt!
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint64_t atomic_widths_loop(int n) {
    _Atomic(uint8_t)  a8  = 5u;
    _Atomic(uint16_t) a16 = 100u;
    _Atomic(uint32_t) a32 = 1000u;
    _Atomic(uint64_t) a64 = 10000ULL;

    uint64_t acc = 0;
    for (int i = 0; i < n; ++i) {
        uint8_t  old8  = atomic_fetch_add(&a8, 3u);
        uint16_t new16 = (a16 += 7u); // compound assignment returns NEW value!
        uint32_t old32 = atomic_fetch_xor(&a32, (uint32_t)(i * 17 + 1));
        atomic_thread_fence(memory_order_seq_cst);
        uint64_t old64 = atomic_exchange(&a64, old32 + (uint64_t)new16 + (uint64_t)i);

        acc = acc * 131ULL + (uint64_t)old8 + (uint64_t)new16 + (uint64_t)old32 + old64;
    }
    acc ^= (uint64_t)atomic_load(&a8) + ((uint64_t)atomic_load(&a16) << 8)
         + ((uint64_t)atomic_load(&a32) << 24) + atomic_load(&a64);
    return acc;
}

int main(void) {
    int n = 20 * g_seed;
    uint64_t got = atomic_widths_loop(n);

    // Exact deterministic reference simulation
    uint8_t  r8  = 5u;
    uint16_t r16 = 100u;
    uint32_t r32 = 1000u;
    uint64_t r64 = 10000ULL;
    uint64_t exp = 0;
    for (int i = 0; i < n; ++i) {
        uint8_t old8 = r8; r8 = (uint8_t)(r8 + 3u);
        r16 = (uint16_t)(r16 + 7u); uint16_t new16 = r16;
        uint32_t old32 = r32; r32 ^= (uint32_t)(i * 17 + 1);
        uint64_t old64 = r64; r64 = (uint64_t)old32 + (uint64_t)new16 + (uint64_t)i;
        exp = exp * 131ULL + (uint64_t)old8 + (uint64_t)new16 + (uint64_t)old32 + old64;
    }
    exp ^= (uint64_t)r8 + ((uint64_t)r16 << 8) + ((uint64_t)r32 << 24) + r64;

    if (got != exp) {
        printf("FAIL 09_atomic_fence_dse_barrier got=0x%llx exp=0x%llx\n",
               (unsigned long long)got, (unsigned long long)exp);
        return 1;
    }

    printf("OK 09_atomic_fence_dse_barrier checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
