// `static inline` function with internal `static` local state called from 5 distinct functions!
// C99/C11 6.7.4: All inlined call sites in the TU MUST share the SINGLE `static` local variable,
// NEVER clone a separate static counter per inlined call site!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

static inline int next_seq_id(int step) {
    static int counter = 100;
    counter += step;
    return counter;
}

static inline int *get_shared_counter_addr(void) {
    static int box = 500;
    return &box;
}

__attribute__((noinline)) static int site_alpha(int s) { return next_seq_id(1 * s) + (*get_shared_counter_addr() += 2); }
__attribute__((noinline)) static int site_beta(int s)  { return next_seq_id(2 * s) + (*get_shared_counter_addr() += 3); }
__attribute__((noinline)) static int site_gamma(int s) { return next_seq_id(3 * s) + (*get_shared_counter_addr() += 5); }
__attribute__((noinline)) static int site_delta(int s) {
    int sum = 0;
    for (int i = 0; i < 4; ++i) {
        sum += next_seq_id(1 * s);
    }
    return sum;
}
__attribute__((noinline)) static int site_epsilon(void) {
    return next_seq_id(0);
}

int main(void) {
    int s = g_seed;
    int a = site_alpha(s); // counter=101, box=502 -> 603
    int b = site_beta(s);  // counter=103, box=505 -> 608
    int c = site_gamma(s); // counter=106, box=510 -> 616
    int d = site_delta(s); // counter=107,108,109,110 -> 434
    int e = site_epsilon(); // counter=110

    if (a != 603 || b != 608 || c != 616 || d != 434 || e != 110) {
        printf("FAIL 04_inline_shared_static_local a=%d b=%d c=%d d=%d e=%d\n", a, b, c, d, e);
        return 1;
    }
    if (get_shared_counter_addr() != get_shared_counter_addr() || *get_shared_counter_addr() != 510) {
        printf("FAIL 04_inline_shared_static_local box=%d\n", *get_shared_counter_addr());
        return 2;
    }

    uint64_t cks = (uint64_t)(a * 10000 + b * 100 + c + d + e);
    printf("OK 04_inline_shared_static_local checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
