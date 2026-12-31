#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define ARR_LEN 65536
#define BASE_ROUNDS 4

static volatile uint64_t g_seed = 0xA0761D6478BD642FULL;
static volatile uint64_t g_sink = 0;

static inline void swap_u64(uint64_t *a, uint64_t *b) {
    uint64_t t = *a;
    *a = *b;
    *b = t;
}

static inline uint64_t median3_u64(uint64_t a, uint64_t b, uint64_t c) {
    if (a < b) {
        if (b < c) return b;
        return (a < c) ? c : a;
    } else {
        if (a < c) return a;
        return (b < c) ? c : b;
    }
}

static void insertion_sort(uint64_t *arr, int lo, int hi) {
    for (int i = lo + 1; i <= hi; i++) {
        uint64_t key = arr[i];
        int j = i - 1;
        while (j >= lo && arr[j] > key) {
            arr[j + 1] = arr[j];
            j--;
        }
        arr[j + 1] = key;
    }
}

static void sift_down(uint64_t *base, int root, int count) {
    while (root * 2 + 1 < count) {
        int child = root * 2 + 1;
        if (child + 1 < count && base[child] < base[child + 1]) {
            child++;
        }
        if (base[root] < base[child]) {
            swap_u64(&base[root], &base[child]);
            root = child;
        } else {
            break;
        }
    }
}

static void heapsort_range(uint64_t *arr, int lo, int hi) {
    uint64_t *base = arr + lo;
    int count = hi - lo + 1;
    for (int r = count / 2 - 1; r >= 0; r--) {
        sift_down(base, r, count);
    }
    for (int end = count - 1; end > 0; end--) {
        swap_u64(&base[0], &base[end]);
        sift_down(base, 0, end);
    }
}

static void introsort_rec(uint64_t *arr, int lo, int hi, int depth_limit) {
    while (hi - lo > 16) {
        if (depth_limit <= 0) {
            heapsort_range(arr, lo, hi);
            return;
        }
        depth_limit--;
        int mid = lo + ((hi - lo) >> 1);
        uint64_t pivot = median3_u64(arr[lo], arr[mid], arr[hi]);
        int i = lo;
        int j = hi;
        for (;;) {
            while (arr[i] < pivot) i++;
            while (arr[j] > pivot) j--;
            if (i >= j) break;
            swap_u64(&arr[i], &arr[j]);
            i++;
            j--;
        }
        if (j - lo < hi - (j + 1)) {
            introsort_rec(arr, lo, j, depth_limit);
            lo = j + 1;
        } else {
            introsort_rec(arr, j + 1, hi, depth_limit);
            hi = j;
        }
    }
    if (hi > lo) {
        insertion_sort(arr, lo, hi);
    }
}

__attribute__((noinline))
static uint64_t run_bench(int n, int rounds, uint64_t seed) {
    uint64_t *buf = (uint64_t *)malloc((size_t)n * sizeof(uint64_t));
    if (!buf) return 0;

    uint64_t st = seed;
    uint64_t acc = 0xE7037ED1A0B428DBULL ^ seed;

    for (int rd = 0; rd < rounds; rd++) {
        for (int i = 0; i < n; i++) {
            st ^= st << 13;
            st ^= st >> 7;
            st ^= st << 17;
            if ((rd & 1) == 0) {
                buf[i] = st;
            } else {
                /* Duplicate-heavy + organ-pipe pattern to stress partition & heapsort fallback */
                uint64_t ramp = (i < (n >> 1)) ? (uint64_t)i : (uint64_t)(n - i);
                buf[i] = ((st & 0x3FFULL) << 20) ^ (ramp * 17ULL);
            }
        }

        int depth = (rd == 2) ? 6 : 32;
        introsort_rec(buf, 0, n - 1, depth);

        for (int i = 1; i < n; i++) {
            if (buf[i] < buf[i - 1]) {
                free(buf);
                return 0xDEAD0000DEAD0001ULL;
            }
        }
        for (int i = 0; i < n; i += 7) {
            acc ^= buf[i] + 0x9E3779B97F4A7C15ULL + (acc << 6) + (acc >> 2);
        }
        st ^= buf[n >> 1];
    }

    free(buf);
    return acc;
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }
    int n = ARR_LEN;
    int rounds = BASE_ROUNDS;
    if (div > 1) {
        rounds = BASE_ROUNDS / div;
        if (rounds < 1) {
            rounds = 1;
            n = ARR_LEN / (div / BASE_ROUNDS > 1 ? (div / BASE_ROUNDS) : 1);
            if (n < 1024) n = 1024;
        }
    }

    uint64_t csum = run_bench(n, rounds, g_seed);
    g_sink = csum;

    const uint64_t expected_full = 0x9F1B5F9D75953DD2ULL;
    const uint64_t expected_quick = 0xAD4635E1636191E8ULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL introsort_u64: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL introsort_u64(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH introsort_u64 checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
