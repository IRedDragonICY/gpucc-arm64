// LICM Zero-Trip Null/Divide Fault Trap:
// When n == 0, inv_ptr is NULL, p is NULL, and inv_denom is 0.
// Unsound LICM hoisting *inv_ptr, *p, or (100 / inv_denom) into the preheader before `i < n`
// immediately crashes with SIGSEGV or SIGFPE!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

struct InvBox {
    int x;
    int y;
};

__attribute__((noinline))
static int64_t licm_zero_trip_guard(int n, const int *p, const struct InvBox *inv_ptr,
                                    int inv_denom, const int *arr) {
    int64_t sum = 42;
    for (int i = 0; i < n; ++i) {
        int hoisted_cand1 = *p + inv_ptr->x * 3 + inv_ptr->y;
        int hoisted_cand2 = 1000 / inv_denom;
        sum += (int64_t)arr[i] + (int64_t)hoisted_cand1 + (int64_t)hoisted_cand2;
    }
    return sum;
}

__attribute__((noinline))
static int64_t licm_nested_zero_inner(int outer_n, int inner_m,
                                      const struct InvBox *inner_only_ptr) {
    int64_t total = 7;
    for (int o = 0; o < outer_n; ++o) {
        total += (int64_t)(o + 1);
        for (int k = 0; k < inner_m; ++k) {
            total += (int64_t)(inner_only_ptr->x * (o + 2) + k);
        }
    }
    return total;
}

int main(void) {
    int zero = g_seed - 1; // runtime 0
    int arr[4] = {10, 20, 30, 40};

    // Zero-trip with NULL pointers and 0 divisor!
    int64_t r0 = licm_zero_trip_guard(zero, NULL, NULL, zero, arr);
    if (r0 != 42) {
        printf("FAIL 01_licm_zero_trip_null_trap r0=%lld\n", (long long)r0);
        return 1;
    }

    // Negative n must also execute 0 iterations safely
    int64_t rneg = licm_zero_trip_guard(zero - 5, NULL, NULL, zero, NULL);
    if (rneg != 42) {
        printf("FAIL 01_licm_zero_trip_null_trap rneg=%lld\n", (long long)rneg);
        return 2;
    }

    // Non-zero n with valid pointers and divisor
    int pval = 9;
    struct InvBox box = {4, -5};
    int64_t rpos = licm_zero_trip_guard(4 * g_seed, &pval, &box, 8 * g_seed, arr);
    // cand1 = 9 + 12 - 5 = 16; cand2 = 1000/8 = 125; each iter adds arr[i] + 141
    // 42 + (10+20+30+40) + 4*141 = 42 + 100 + 564 = 706
    if (rpos != 706) {
        printf("FAIL 01_licm_zero_trip_null_trap rpos=%lld\n", (long long)rpos);
        return 3;
    }

    // Outer executes 5 trips, inner executes 0 trips with NULL inner_only_ptr
    int64_t rn0 = licm_nested_zero_inner(5 * g_seed, zero, NULL);
    if (rn0 != 7 + 1 + 2 + 3 + 4 + 5) {
        printf("FAIL 01_licm_zero_trip_null_trap rn0=%lld\n", (long long)rn0);
        return 4;
    }

    int64_t rn1 = licm_nested_zero_inner(3 * g_seed, 2 * g_seed, &box);
    uint64_t cks = (uint64_t)r0 ^ ((uint64_t)rpos << 8) ^ ((uint64_t)rn0 << 20) ^ ((uint64_t)rn1 << 32);
    printf("OK 01_licm_zero_trip_null_trap checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
