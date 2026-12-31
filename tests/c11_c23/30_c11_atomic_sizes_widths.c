// FLAGS: -std=c11
// 8-bit, 16-bit, 32-bit, and 64-bit atomic load/store/exchange/fetch_add/CAS including sign & wrap.

#include <stdatomic.h>
#include <stdint.h>

int main(void) {
    // 8-bit
    _Atomic(uint8_t) a8 = 250;
    if (atomic_fetch_add(&a8, 10) != 250) return 1;
    if (atomic_load(&a8) != 4) return 2; // wraps modulo 256
    uint8_t e8 = 4;
    if (!atomic_compare_exchange_strong(&a8, &e8, 200)) return 3;
    if (atomic_load(&a8) != 200) return 4;

    _Atomic(int8_t) s8 = -10;
    if (atomic_fetch_sub(&s8, 5) != -10) return 5;
    if (atomic_load(&s8) != -15) return 6;

    // 16-bit
    _Atomic(uint16_t) a16 = 65530;
    if (atomic_fetch_add(&a16, 10) != 65530) return 7;
    if (atomic_load(&a16) != 4) return 8;
    uint16_t e16 = 4;
    if (!atomic_compare_exchange_strong(&a16, &e16, 0xBEEF)) return 9;
    if (atomic_load(&a16) != 0xBEEF) return 10;

    // 32-bit
    _Atomic(int32_t) a32 = -100000;
    if (atomic_fetch_add(&a32, 250000) != -100000) return 11;
    if (atomic_load(&a32) != 150000) return 12;

    // 64-bit
    _Atomic(uint64_t) a64 = 0xFFFFFFFFFFFFFFF0ULL;
    if (atomic_fetch_add(&a64, 0x20ULL) != 0xFFFFFFFFFFFFFFF0ULL) return 13;
    if (atomic_load(&a64) != 0x10ULL) return 14;
    return 0;
}
