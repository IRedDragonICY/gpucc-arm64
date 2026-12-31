// Countdown loops: `unsigned i = n; while (i-- > 0)`, `for (size_t i = n; i-- > 0;)`, and `do-while`.
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint64_t while_postdec_u32(unsigned n, const int *arr) {
    unsigned i = n;
    uint64_t acc = 17;
    while (i-- > 0u) {
        acc = acc * 31ULL + (uint64_t)(uint32_t)arr[i] + (uint64_t)i;
    }
    // After exit from while (i-- > 0u), unsigned i MUST have wrapped to UINT_MAX!
    if (i != ~0u) {
        return 0xBAD00001ULL;
    }
    return acc;
}

__attribute__((noinline))
static uint64_t for_postdec_size_t(size_t n) {
    uint64_t sum = 0;
    for (size_t i = n; i-- > 0; ) {
        sum += (uint64_t)(i * 3 + 1);
    }
    return sum;
}

__attribute__((noinline))
static int64_t dowhile_predec(int n) {
    int k = n;
    int64_t prod_sum = 0;
    do {
        prod_sum += (int64_t)k * 7;
    } while (--k > 0);
    return prod_sum * 100 + k;
}

int main(void) {
    int s = g_seed;
    int arr[20];
    for (int i = 0; i < 20; ++i) arr[i] = (i + 1) * 5 * s;

    uint64_t w0 = while_postdec_u32((unsigned)(s - 1), arr);
    if (w0 != 17ULL) {
        printf("FAIL 05_countdown_and_postdec_loops w0=0x%llx\n", (unsigned long long)w0);
        return 1;
    }
    uint64_t w1 = while_postdec_u32(1u, arr);
    if (w1 != 17ULL * 31ULL + 5ULL + 0ULL) {
        printf("FAIL 05_countdown_and_postdec_loops w1=%llu\n", (unsigned long long)w1);
        return 2;
    }
    uint64_t w17 = while_postdec_u32(17u, arr);
    if (w17 == 0xBAD00001ULL) {
        printf("FAIL 05_countdown_and_postdec_loops post-exit i wrap broken\n");
        return 3;
    }

    uint64_t f0 = for_postdec_size_t(0);
    uint64_t f10 = for_postdec_size_t(10); // sum_{i=0..9} (3i+1) = 3*45 + 10 = 145
    if (f0 != 0 || f10 != 145ULL) {
        printf("FAIL 05_countdown_and_postdec_loops f0=%llu f10=%llu\n",
               (unsigned long long)f0, (unsigned long long)f10);
        return 4;
    }

    int64_t d1 = dowhile_predec(1 * s); // k=1 -> 7, --k=0 -> exits with k=0 -> 700
    int64_t d6 = dowhile_predec(6 * s); // 7*(6+5+4+3+2+1)=147 -> 14700
    if (d1 != 700 || d6 != 14700) {
        printf("FAIL 05_countdown_and_postdec_loops d1=%lld d6=%lld\n",
               (long long)d1, (long long)d6);
        return 5;
    }

    uint64_t cks = w0 ^ w1 ^ w17 ^ f10 ^ (uint64_t)d6;
    printf("OK 05_countdown_and_postdec_loops checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
