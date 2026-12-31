// LICM Store-Capture Trap:
// Expressions that appear loop-invariant on most iterations (`scale * (*factor_ptr) + bias`)
// have an operand conditionally mutated on iteration k == 5 (both scalar and via aliased pointer).
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static int64_t licm_scalar_capture(int n, int trigger, int init_scale, int init_bias) {
    int scale = init_scale;
    int bias = init_bias;
    int64_t acc = 0;
    for (int k = 0; k < n; ++k) {
        int pseudo_inv = scale * 17 + bias * 5;
        acc += (int64_t)pseudo_inv + (int64_t)k;
        if (k == trigger) {
            scale = scale * 2 + 3;
            bias -= 11;
        }
    }
    return acc;
}

__attribute__((noinline))
static int64_t licm_memory_capture(int n, int trigger, const int *factor_ptr, int *write_slot) {
    int64_t acc = 0;
    for (int k = 0; k < n; ++k) {
        int term = (*factor_ptr) * 19 + 7;
        acc += (int64_t)term * (int64_t)(k + 1);
        if (k == trigger) {
            *write_slot += 100;
        }
    }
    return acc;
}

int main(void) {
    int s = g_seed;
    int64_t got1 = licm_scalar_capture(12, 5 * s, 4 * s, 9 * s);

    int sc = 4, bi = 9;
    int64_t exp1 = 0;
    for (int k = 0; k < 12; ++k) {
        exp1 += (int64_t)(sc * 17 + bi * 5) + k;
        if (k == 5) { sc = sc * 2 + 3; bi -= 11; }
    }
    if (got1 != exp1) {
        printf("FAIL 02_licm_conditional_store_capture scalar got=%lld exp=%lld\n",
               (long long)got1, (long long)exp1);
        return 1;
    }

    // Aliased: factor_ptr and write_slot point to the same int!
    int shared = 6 * s;
    int64_t got2 = licm_memory_capture(10, 5 * s, &shared, &shared);
    int f = 6;
    int64_t exp2 = 0;
    for (int k = 0; k < 10; ++k) {
        exp2 += (int64_t)(f * 19 + 7) * (int64_t)(k + 1);
        if (k == 5) f += 100;
    }
    if (got2 != exp2 || shared != 106) {
        printf("FAIL 02_licm_conditional_store_capture mem got=%lld exp=%lld shared=%d\n",
               (long long)got2, (long long)exp2, shared);
        return 2;
    }

    uint64_t cks = (uint64_t)got1 ^ ((uint64_t)got2 * 2654435761ULL);
    printf("OK 02_licm_conditional_store_capture checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
