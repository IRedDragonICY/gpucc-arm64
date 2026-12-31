// C99/C11/C23 `_Bool` / `bool` canonicalization (0 or 1) from bitmasks, high-32-bit values,
// pointers, and IEEE-754 doubles (+0.0, -0.0, subnormals, NaN).
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int bool_from_bitmask(int x) {
    // x & 0x100 has bit 8 set (0x100), low byte is 0x00!
    // Truncating to uint8_t instead of testing != 0 is a classic `_Bool` bug!
    bool b = (x & 0x100);
    return (int)b + 5;
}

__attribute__((noinline))
static int bool_from_high_u64(uint64_t x) {
    // Low 32 bits are 0, bit 40 is 1!
    bool b = x;
    return (int)b * 10 + (b ? 1 : 0);
}

__attribute__((noinline))
static int bool_from_ptr(const void *p) {
    bool b = p;
    return (int)b;
}

__attribute__((noinline))
static int bool_from_double(double d) {
    // -0.0 -> false (0); NaN -> true (1); 0.5 -> true (1)
    bool b = d;
    return (int)b;
}

int main(void) {
    int s = g_seed;
    if (bool_from_bitmask(0x100 * s) != 6) {
        printf("FAIL 07_bool_canonicalization bitmask 0x100\n");
        return 1;
    }
    if (bool_from_bitmask(0x200 * (s - 1)) != 5) {
        printf("FAIL 07_bool_canonicalization bitmask 0\n");
        return 2;
    }

    if (bool_from_high_u64(0x0000010000000000ULL * (uint64_t)s) != 11) {
        printf("FAIL 07_bool_canonicalization high u64\n");
        return 3;
    }
    if (bool_from_high_u64(0ULL) != 0) {
        printf("FAIL 07_bool_canonicalization zero u64\n");
        return 4;
    }

    int local = 7;
    if (bool_from_ptr(&local) != 1 || bool_from_ptr(NULL) != 0) {
        printf("FAIL 07_bool_canonicalization ptr\n");
        return 5;
    }

    double zero = (double)(s - 1);
    double neg_zero = -zero;
    double nan_val = zero / zero;
    if (bool_from_double(zero) != 0 ||
        bool_from_double(neg_zero) != 0 ||
        bool_from_double(0.25 * s) != 1 ||
        bool_from_double(nan_val) != 1) {
        printf("FAIL 07_bool_canonicalization double (+0=%d -0=%d 0.25=%d nan=%d)\n",
               bool_from_double(zero), bool_from_double(neg_zero),
               bool_from_double(0.25 * s), bool_from_double(nan_val));
        return 6;
    }

    int high_bit_val = 0x400;
    high_bit_val += (s - 1);
    const void *dyn_ptr = (s > 0) ? (const void *)&local : NULL;
    bool arr[4] = { (bool)high_bit_val, (bool)neg_zero, (bool)nan_val, (bool)dyn_ptr };
    uint64_t cks = (uint64_t)arr[0] + ((uint64_t)arr[1] << 4) + ((uint64_t)arr[2] << 8) + ((uint64_t)arr[3] << 12);
    if (cks != 0x1101ULL) {
        printf("FAIL 07_bool_canonicalization arr cks=0x%llx\n", (unsigned long long)cks);
        return 7;
    }

    printf("OK 07_bool_canonicalization checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
