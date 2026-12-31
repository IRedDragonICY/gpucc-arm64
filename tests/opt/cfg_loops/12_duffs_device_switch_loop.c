// Classic Duff's device (`switch` jumping into the middle of a `do-while` loop body).
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static void duff_transform_copy(int32_t *dst, const int32_t *src, int count, int32_t bias) {
    if (count <= 0) return;
    int n = (count + 7) / 8;
    switch (count % 8) {
        case 0: do { *dst++ = *src++ * 3 + bias; /* fallthrough */
        case 7:      *dst++ = *src++ * 3 + bias; /* fallthrough */
        case 6:      *dst++ = *src++ * 3 + bias; /* fallthrough */
        case 5:      *dst++ = *src++ * 3 + bias; /* fallthrough */
        case 4:      *dst++ = *src++ * 3 + bias; /* fallthrough */
        case 3:      *dst++ = *src++ * 3 + bias; /* fallthrough */
        case 2:      *dst++ = *src++ * 3 + bias; /* fallthrough */
        case 1:      *dst++ = *src++ * 3 + bias;
                } while (--n > 0);
    }
}

int main(void) {
    int s = g_seed;
    int32_t src[40], dst[40];
    for (int i = 0; i < 40; ++i) src[i] = (i * 9 - 50) * s;

    uint64_t cks = 0xD0FFULL;
    for (int len = 0; len <= 35; ++len) {
        for (int i = 0; i < 40; ++i) dst[i] = 0x7777777;
        duff_transform_copy(dst, src, len, 13);
        for (int i = 0; i < len; ++i) {
            int32_t exp = src[i] * 3 + 13;
            if (dst[i] != exp) {
                printf("FAIL 12_duffs_device_switch_loop len=%d i=%d got=%d exp=%d\n",
                       len, i, dst[i], exp);
                return 1;
            }
            cks = cks * 131ULL + (uint64_t)(uint32_t)dst[i];
        }
        if (dst[len] != 0x7777777) {
            printf("FAIL 12_duffs_device_switch_loop overrun at len=%d\n", len);
            return 2;
        }
    }

    printf("OK 12_duffs_device_switch_loop checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
