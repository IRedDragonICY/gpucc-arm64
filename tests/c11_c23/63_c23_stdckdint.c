// FLAGS: -std=c23
// C23 <stdckdint.h>: ckd_add, ckd_sub, ckd_mul overflow and non-overflow across widths & signedness.

#include <limits.h>
#include <stdint.h>

#if defined(__GNUC__) && !defined(__clang__) && __GNUC__ < 14
// GCC 13 does not ship <stdckdint.h> (added in GCC 14); Clang 18 and gpucc run the full test.
int main(void) { return 0; }
#else

#include <stdckdint.h>

int main(void) {
    // Signed int add: non-overflow & overflow
    int ri = 0;
    if (ckd_add(&ri, 100, 200) != false || ri != 300) return 1;
    if (ckd_add(&ri, INT_MAX, 1) != true || ri != INT_MIN) return 2;
    if (ckd_add(&ri, INT_MIN, -1) != true || ri != INT_MAX) return 3;

    // Unsigned int add: non-overflow & overflow
    unsigned int rui = 0;
    if (ckd_add(&rui, 10u, 20u) != false || rui != 30u) return 4;
    if (ckd_add(&rui, UINT_MAX, 5u) != true || rui != 4u) return 5;

    // Signed int sub: non-overflow & overflow
    if (ckd_sub(&ri, 50, 75) != false || ri != -25) return 6;
    if (ckd_sub(&ri, INT_MIN, 1) != true || ri != INT_MAX) return 7;
    if (ckd_sub(&ri, INT_MAX, -1) != true || ri != INT_MIN) return 8;

    // Unsigned sub underflow
    if (ckd_sub(&rui, 5u, 10u) != true || rui != (UINT_MAX - 4u)) return 9;

    // Signed & unsigned mul
    if (ckd_mul(&ri, 1000, 2000) != false || ri != 2000000) return 10;
    if (ckd_mul(&ri, 100000, 100000) != true) return 11;
    if (ckd_mul(&rui, 65536u, 65536u) != true || rui != 0u) return 12;

    // 64-bit signed & unsigned
    int64_t r64 = 0;
    if (ckd_add(&r64, INT64_MAX, (int64_t)1) != true || r64 != INT64_MIN) return 13;
    if (ckd_mul(&r64, (int64_t)1000000, (int64_t)1000000) != false || r64 != 1000000000000LL) return 14;

    uint64_t ru64 = 0;
    if (ckd_add(&ru64, UINT64_MAX, (uint64_t)1) != true || ru64 != 0ULL) return 15;

    // Narrow destination (int8_t / uint8_t) with wider operands
    uint8_t ru8 = 0;
    if (ckd_add(&ru8, 200, 55) != false || ru8 != 255) return 16;
    if (ckd_add(&ru8, 200, 56) != true || ru8 != 0) return 17;

    int8_t rs8 = 0;
    if (ckd_sub(&rs8, -100, 29) != true || rs8 != 127) return 18;
    if (ckd_mul(&rs8, 16, 8) != true || rs8 != -128) return 19;
    return 0;
}

#endif
