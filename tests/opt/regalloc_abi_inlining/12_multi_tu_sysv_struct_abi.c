// EXTRA_SOURCES: helpers/sysv_struct_abi_helper.c
// Cross-TU System V AMD64 struct ABI torture:
// Mixed (INTEGER, SSE) 16B, (SSE, INTEGER) 16B, and 24B MEMORY-class (`sret`) struct passing & return!
#include <stdint.h>
#include <stdio.h>
#include "helpers/sysv_struct_abi_helper.h"

static volatile int g_seed = 1;

int main(void) {
    int s = g_seed;
    uint64_t cks = 0;

    for (int i = 1; i <= 12; ++i) {
        struct IntDouble16 id = {(int64_t)(i * 10 * s), (double)i * 1.25};
        struct FloatPairInt16 fp = {(float)i * 0.5f, (float)i * 1.5f, i * 3, i * 2};
        struct MemStruct24 ms = {(int64_t)(i * 100), (double)i * 2.5, i + 7, i + 11};

        struct IntDouble16 id2 = xtu_transform_id16(id, 3);
        struct FloatPairInt16 fp2 = xtu_transform_fpi16(fp, 0.25f);
        struct MemStruct24 res = xtu_combine_mem24(id2, ms, fp2);

        int64_t exp_tag = id.tag * 3LL + 7LL;
        double  exp_val = id.val * 3.0 - 0.5;
        int32_t exp_lo  = fp.lo + fp.hi;
        int32_t exp_hi  = fp.lo - fp.hi;
        int64_t exp_a   = exp_tag + ms.a * 3LL + (int64_t)exp_lo;
        double  exp_b   = exp_val + ms.b * 2.0 + (double)((fp.f0 + 0.25f) + (fp.f1 * 2.0f - 0.25f));
        int32_t exp_c   = ms.c + exp_hi;
        int32_t exp_d   = ms.d * 2 - exp_lo;

        if (res.a != exp_a || res.b != exp_b || res.c != exp_c || res.d != exp_d) {
            printf("FAIL 12_multi_tu_sysv_struct_abi i=%d got={%lld,%g,%d,%d} exp={%lld,%g,%d,%d}\n",
                   i, (long long)res.a, res.b, res.c, res.d,
                   (long long)exp_a, exp_b, exp_c, exp_d);
            return 1;
        }
        cks = cks * 131ULL ^ (uint64_t)res.a ^ (uint64_t)(int64_t)(res.b * 16.0)
            ^ ((uint64_t)(uint32_t)res.c << 16) ^ (uint64_t)(uint32_t)res.d;
    }

    printf("OK 12_multi_tu_sysv_struct_abi checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
