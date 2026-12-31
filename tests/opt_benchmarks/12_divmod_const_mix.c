#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define ARR_N 4096
#define BASE_REPS 120

static volatile uint64_t g_seed = 0x94D049BB133111EBULL;
static volatile uint64_t g_sink = 0;

__attribute__((noinline))
static uint64_t divmod_u32_kernel(const uint32_t *a, int n, uint32_t salt) {
    uint64_t acc = 0;
    for (int i = 0; i < n; i++) {
        uint32_t v = a[i] ^ salt;
        uint32_t q = (v / 3u) + (v / 5u) + (v / 7u) + (v / 10u) +
                     (v / 12u) + (v / 60u) + (v / 100u) + (v / 1000u);
        uint32_t r = (v % 3u) + (v % 5u) + (v % 7u) + (v % 10u) +
                     (v % 12u) + (v % 60u) + (v % 100u) + (v % 1000u);
        acc += ((uint64_t)q << 12) ^ (uint64_t)r;
    }
    return acc;
}

__attribute__((noinline))
static uint64_t divmod_i32_kernel(const int32_t *a, int n, int32_t salt) {
    uint64_t acc = 0;
    for (int i = 0; i < n; i++) {
        int32_t v = a[i] + salt;
        int32_t q = (v / 3) + (v / 5) + (v / 7) + (v / 10) +
                    (v / 12) + (v / 60) + (v / 100) + (v / 1000);
        int32_t r = (v % 3) + (v % 5) + (v % 7) + (v % 10) +
                    (v % 12) + (v % 60) + (v % 100) + (v % 1000);
        acc ^= ((uint64_t)(uint32_t)q << 17) + (uint64_t)(uint32_t)r + (acc >> 3);
    }
    return acc;
}

__attribute__((noinline))
static uint64_t divmod_u64_kernel(const uint64_t *a, int n, uint64_t salt) {
    uint64_t acc = 0;
    for (int i = 0; i < n; i++) {
        uint64_t v = a[i] ^ salt;
        uint64_t q = (v / 3ULL) ^ (v / 5ULL) ^ (v / 7ULL) ^ (v / 10ULL) ^
                     (v / 12ULL) ^ (v / 60ULL) ^ (v / 100ULL) ^ (v / 1000ULL);
        uint64_t r = (v % 3ULL) + (v % 5ULL) + (v % 7ULL) + (v % 10ULL) +
                     (v % 12ULL) + (v % 60ULL) + (v % 100ULL) + (v % 1000ULL);
        acc += (q ^ (r * 0x9E3779B9ULL));
    }
    return acc;
}

__attribute__((noinline))
static uint64_t divmod_i64_kernel(const int64_t *a, int n, int64_t salt) {
    uint64_t acc = 0;
    for (int i = 0; i < n; i++) {
        int64_t v = a[i] + salt;
        int64_t q = (v / 3LL) + (v / 5LL) - (v / 7LL) + (v / 10LL) -
                    (v / 12LL) + (v / 60LL) - (v / 100LL) + (v / 1000LL);
        int64_t r = (v % 3LL) + (v % 5LL) + (v % 7LL) + (v % 10LL) +
                    (v % 12LL) + (v % 60LL) + (v % 100LL) + (v % 1000LL);
        acc ^= (uint64_t)q + ((uint64_t)r * 0x517CC1B727220A95ULL) + (acc << 5);
    }
    return acc;
}

__attribute__((noinline))
static uint64_t run_bench(int reps, uint64_t seed) {
    static uint32_t u32_arr[ARR_N];
    static int32_t  i32_arr[ARR_N];
    static uint64_t u64_arr[ARR_N];
    static int64_t  i64_arr[ARR_N];

    uint64_t st = seed;
    for (int i = 0; i < ARR_N; i++) {
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        u32_arr[i] = (uint32_t)(st >> 16);
        /* Strictly bounded in [-2^28, 2^28] so arithmetic never overflows */
        i32_arr[i] = (int32_t)((int64_t)(st & 0x1FFFFFFFULL) - 0x10000000LL);
        st = st * 6364136223846793005ULL + 1442695040888963407ULL;
        u64_arr[i] = st;
        /* Strictly bounded in [-2^58, 2^58] so arithmetic never overflows */
        i64_arr[i] = (int64_t)(st >> 6) - (1LL << 57);
    }

    uint64_t acc = 0xBF58476D1CE4E5B9ULL ^ seed;
    for (int r = 0; r < reps; r++) {
        uint64_t a1 = divmod_u32_kernel(u32_arr, ARR_N, (uint32_t)(r * 2654435761u));
        uint64_t a2 = divmod_i32_kernel(i32_arr, ARR_N, (int32_t)(r * 17 - 800));
        uint64_t a3 = divmod_u64_kernel(u64_arr, ARR_N, (uint64_t)r * 0x9E3779B97F4A7C15ULL);
        uint64_t a4 = divmod_i64_kernel(i64_arr, ARR_N, (int64_t)(r * 101 - 5000));
        acc ^= a1 + (a2 << 7) + (a3 >> 3) + (a4 * 131ULL);
        acc = (acc << 11) | (acc >> 53);
    }
    return acc;
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }
    int reps = BASE_REPS / div;
    if (reps < 1) reps = 1;

    uint64_t csum = run_bench(reps, g_seed);
    g_sink = csum;

    const uint64_t expected_full = 0xC3BDC539EA1B153AULL;
    const uint64_t expected_quick = 0x195C7B7321B63C73ULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL divmod_const_mix: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL divmod_const_mix(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH divmod_const_mix checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
