// Extreme GP Spiller Torture:
// 28 simultaneously live `uint64_t`/`int64_t` variables across loop iterations, function calls
// (clobbering all caller-saved GP regs), signed `idiv`/`imod` (clobbering RAX/RDX), and
// variable shifts (clobbering RCX/CL)!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint64_t call_clobber_all_caller_gp(uint64_t a, uint64_t b, uint64_t c,
                                           uint64_t d, uint64_t e, uint64_t f) {
    return (a ^ (b * 3ULL)) + (c ^ (d * 5ULL)) + (e ^ (f * 7ULL)) + 0x9E3779B9ULL;
}

__attribute__((noinline))
static uint64_t run_28_live_gp(uint64_t base, int trips) {
    uint64_t v01 = base +  1ULL, v02 = base +  2ULL, v03 = base +  3ULL, v04 = base +  4ULL;
    uint64_t v05 = base +  5ULL, v06 = base +  6ULL, v07 = base +  7ULL, v08 = base +  8ULL;
    uint64_t v09 = base +  9ULL, v10 = base + 10ULL, v11 = base + 11ULL, v12 = base + 12ULL;
    uint64_t v13 = base + 13ULL, v14 = base + 14ULL, v15 = base + 15ULL, v16 = base + 16ULL;
    uint64_t v17 = base + 17ULL, v18 = base + 18ULL, v19 = base + 19ULL, v20 = base + 20ULL;
    uint64_t v21 = base + 21ULL, v22 = base + 22ULL, v23 = base + 23ULL, v24 = base + 24ULL;
    uint64_t v25 = base + 25ULL, v26 = base + 26ULL, v27 = base + 27ULL, v28 = base + 28ULL;

    for (int i = 0; i < trips; ++i) {
        unsigned sh = (unsigned)((v04 + (uint64_t)i) & 7ULL) + 1u; // variable shift -> CL!
        int64_t denom = (int64_t)((v07 & 15ULL) + 3ULL);           // runtime idiv -> RAX/RDX!
        int64_t quot = (int64_t)(v13 & 0x7FFFFFFFULL) / denom;
        int64_t rem  = (int64_t)(v14 & 0x7FFFFFFFULL) % denom;

        uint64_t mix = call_clobber_all_caller_gp(v01, v08, v15, v21, v26, v28);

        v01 = (v01 << sh) ^ v28 ^ mix;
        v02 = (v02 + v01) ^ (uint64_t)quot;
        v03 = (v03 >> sh) + v02;
        v04 = v04 + v03 + (uint64_t)rem;
        v05 = (v05 ^ v04) + 11ULL;
        v06 = (v06 + v05) ^ (v27 << 1);
        v07 = v07 + (v06 & 0xFFFFULL);
        v08 = (v08 ^ v07) + v25;
        v09 = v09 + v08 + 19ULL;
        v10 = (v10 << ((sh & 3u) + 1u)) ^ v09;
        v11 = v11 + v10;
        v12 = (v12 ^ v11) + v24;
        v13 = v13 + v12 + 23ULL;
        v14 = (v14 ^ v13) + v23;
        v15 = v15 + v14;
        v16 = (v16 >> 1) ^ v15;
        v17 = v17 + v16 + 29ULL;
        v18 = (v18 ^ v17) + v22;
        v19 = v19 + v18;
        v20 = (v20 << 1) ^ v19;
        v21 = v21 + v20 + 31ULL;
        v22 = (v22 ^ v21) + v10;
        v23 = v23 + v22;
        v24 = (v24 ^ v23) + v05;
        v25 = v25 + v24 + 37ULL;
        v26 = (v26 ^ v25) + v03;
        v27 = v27 + v26;
        v28 = (v28 ^ v27) + mix;
    }

    return v01 ^ v02 ^ v03 ^ v04 ^ v05 ^ v06 ^ v07 ^ v08 ^ v09 ^ v10 ^ v11 ^ v12 ^ v13 ^ v14
         ^ v15 ^ v16 ^ v17 ^ v18 ^ v19 ^ v20 ^ v21 ^ v22 ^ v23 ^ v24 ^ v25 ^ v26 ^ v27 ^ v28;
}

static uint64_t ref_28_array(uint64_t base, int trips) {
    uint64_t v[29];
    for (int k = 1; k <= 28; ++k) v[k] = base + (uint64_t)k;
    for (int i = 0; i < trips; ++i) {
        unsigned sh = (unsigned)((v[4] + (uint64_t)i) & 7ULL) + 1u;
        int64_t denom = (int64_t)((v[7] & 15ULL) + 3ULL);
        int64_t quot = (int64_t)(v[13] & 0x7FFFFFFFULL) / denom;
        int64_t rem  = (int64_t)(v[14] & 0x7FFFFFFFULL) % denom;
        uint64_t mix = call_clobber_all_caller_gp(v[1], v[8], v[15], v[21], v[26], v[28]);

        v[1]  = (v[1] << sh) ^ v[28] ^ mix;
        v[2]  = (v[2] + v[1]) ^ (uint64_t)quot;
        v[3]  = (v[3] >> sh) + v[2];
        v[4]  = v[4] + v[3] + (uint64_t)rem;
        v[5]  = (v[5] ^ v[4]) + 11ULL;
        v[6]  = (v[6] + v[5]) ^ (v[27] << 1);
        v[7]  = v[7] + (v[6] & 0xFFFFULL);
        v[8]  = (v[8] ^ v[7]) + v[25];
        v[9]  = v[9] + v[8] + 19ULL;
        v[10] = (v[10] << ((sh & 3u) + 1u)) ^ v[9];
        v[11] = v[11] + v[10];
        v[12] = (v[12] ^ v[11]) + v[24];
        v[13] = v[13] + v[12] + 23ULL;
        v[14] = (v[14] ^ v[13]) + v[23];
        v[15] = v[15] + v[14];
        v[16] = (v[16] >> 1) ^ v[15];
        v[17] = v[17] + v[16] + 29ULL;
        v[18] = (v[18] ^ v[17]) + v[22];
        v[19] = v[19] + v[18];
        v[20] = (v[20] << 1) ^ v[19];
        v[21] = v[21] + v[20] + 31ULL;
        v[22] = (v[22] ^ v[21]) + v[10];
        v[23] = v[23] + v[22];
        v[24] = (v[24] ^ v[23]) + v[5];
        v[25] = v[25] + v[24] + 37ULL;
        v[26] = (v[26] ^ v[25]) + v[3];
        v[27] = v[27] + v[26];
        v[28] = (v[28] ^ v[27]) + mix;
    }
    uint64_t out = 0;
    for (int k = 1; k <= 28; ++k) out ^= v[k];
    return out;
}

int main(void) {
    uint64_t base = 100ULL * (uint64_t)g_seed;
    uint64_t got = run_28_live_gp(base, 12);
    uint64_t exp = ref_28_array(base, 12);

    if (got != exp) {
        printf("FAIL 01_extreme_gp_spiller_28_live got=0x%016llx exp=0x%016llx\n",
               (unsigned long long)got, (unsigned long long)exp);
        return 1;
    }

    printf("OK 01_extreme_gp_spiller_28_live checksum=0x%016llx\n", (unsigned long long)got);
    return 0;
}
