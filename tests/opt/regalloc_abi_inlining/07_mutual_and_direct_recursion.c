// Mutual recursion (`is_even_mut` / `is_odd_mut`, mutually recursive series) & direct recursion
// (Ackermann A(3, 4) = 125, tree recursion) — verifies inliner cycle detection / recursion cutoff!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

static inline int is_odd_mut(unsigned n);

static inline int is_even_mut(unsigned n) {
    if (n == 0u) return 1;
    return is_odd_mut(n - 1u);
}

static inline int is_odd_mut(unsigned n) {
    if (n == 0u) return 0;
    return is_even_mut(n - 1u);
}

static int ackermann(int m, int n) {
    if (m == 0) return n + 1;
    if (n == 0) return ackermann(m - 1, 1);
    return ackermann(m - 1, ackermann(m, n - 1));
}

static int64_t pell_like_tree(int n) {
    if (n <= 0) return 1;
    if (n == 1) return 2;
    return 2 * pell_like_tree(n - 1) + pell_like_tree(n - 2);
}

int main(void) {
    int s = g_seed;
    if (is_even_mut(24u * (unsigned)s) != 1 || is_odd_mut(24u * (unsigned)s) != 0) {
        printf("FAIL 07_mutual_and_direct_recursion even/odd 24\n");
        return 1;
    }
    if (is_even_mut(37u * (unsigned)s) != 0 || is_odd_mut(37u * (unsigned)s) != 1) {
        printf("FAIL 07_mutual_and_direct_recursion even/odd 37\n");
        return 2;
    }

    int ack = ackermann(3 * s, 4 * s); // 2^(4+3) - 3 = 125
    if (ack != 125) {
        printf("FAIL 07_mutual_and_direct_recursion ack=%d exp=125\n", ack);
        return 3;
    }

    int64_t pell10 = pell_like_tree(10 * s);
    // p(0)=1, p(1)=2, p(2)=5, p(3)=12, p(4)=29, p(5)=70, p(6)=169, p(7)=408, p(8)=985, p(9)=2378, p(10)=5741
    if (pell10 != 5741LL) {
        printf("FAIL 07_mutual_and_direct_recursion pell10=%lld exp=5741\n", (long long)pell10);
        return 4;
    }

    uint64_t cks = ((uint64_t)(uint32_t)ack << 16) ^ (uint64_t)pell10;
    printf("OK 07_mutual_and_direct_recursion checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
