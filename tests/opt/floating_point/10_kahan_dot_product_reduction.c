// Kahan compensated summation & FP dot-product reduction:
// In Kahan summation, `c = (t - sum) - y` recovers rounding error!
// An unsound optimizer that simplifies `(t - sum) - y -> (sum + y - sum) - y -> 0.0`
// destroys Kahan compensation and produces massive rounding error!
#include <stdint.h>
#include <stdio.h>

static volatile double g_one = 1.0;

__attribute__((noinline))
static double kahan_sum_with_base(double base, double tiny, int n) {
    double sum = base;
    double c = 0.0;
    for (int i = 0; i < n; ++i) {
        double y = tiny - c;
        double t = sum + y;
        c = (t - sum) - y;
        sum = t;
    }
    return sum - base;
}

__attribute__((noinline))
static double dot_product_f64(const double *a, const double *b, int n) {
    double sum = 0.0;
    for (int i = 0; i < n; ++i) {
        sum += a[i] * b[i];
    }
    return sum;
}

int main(void) {
    double one = g_one;
    // base = 1e16, tiny = 0.25 (exact binary fraction!).
    // Naive `1e16 + 0.25 == 1e16` loses 100% of every 0.25 addition (sum - base == 0.0)!
    // Kahan compensated summation over 1000 steps of 0.25 accumulates exact 250.0!
    double recovered = kahan_sum_with_base(1.0e16 * one, 0.25 * one, 1000);
    if (recovered != 250.0) {
        printf("FAIL 10_kahan_dot_product_reduction kahan got=%.17g exp=250.0\n", recovered);
        return 1;
    }

    double a[32], b[32];
    for (int i = 0; i < 32; ++i) {
        a[i] = (double)(i + 1) * 0.5 * one;
        b[i] = (double)(32 - i) * 0.25 * one;
    }
    // sum_{k=1..32} (k * (33 - k)) / 8 = (33 * 32*33/2 - 32*33*65/6) / 8 = (17424 - 11440) / 8 = 5984 / 8 = 748.0
    double dot = dot_product_f64(a, b, 32);
    if (dot != 748.0) {
        printf("FAIL 10_kahan_dot_product_reduction dot got=%.17g exp=748.0\n", dot);
        return 2;
    }

    uint64_t cks = ((uint64_t)recovered << 16) ^ (uint64_t)dot;
    printf("OK 10_kahan_dot_product_reduction checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
