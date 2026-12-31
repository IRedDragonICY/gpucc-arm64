// Escaped struct field (&s.mid) and interior array element (&arr[3]) mutated across calls.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

struct Triple {
    long left;
    long mid;
    long right;
};

static long *g_mid_slot = NULL;
static int  *g_elem_slot = NULL;

__attribute__((noinline))
static void bind_targets(long *mp, int *ep) {
    g_mid_slot = mp;
    g_elem_slot = ep;
}

__attribute__((noinline))
static void poke_targets(int k) {
    *g_mid_slot += (long)(k * 5 + 1);
    *g_elem_slot ^= (k * 9 + 7);
}

__attribute__((noinline))
static long run_partial_escape(int n, int seed) {
    struct Triple t;
    t.left = 10 * seed;
    t.mid = 20 * seed;
    t.right = 30 * seed;

    int arr[6] = {1, 2, 3, 4, 5, 6};
    arr[3] *= seed;

    bind_targets(&t.mid, &arr[3]);
    long total = 0;
    for (int i = 0; i < n; ++i) {
        t.left += 2;
        t.right -= 1;
        poke_targets(i);
        total += t.left + t.mid * 2 + t.right + (long)arr[3] + (long)arr[i % 6];
    }
    g_mid_slot = NULL;
    g_elem_slot = NULL;
    return total;
}

int main(void) {
    int s = g_seed;
    long got = run_partial_escape(15, s);

    long rl = 10 * s, rm = 20 * s, rr = 30 * s;
    int ra[6] = {1, 2, 3, 4 * s, 5, 6};
    long exp = 0;
    for (int i = 0; i < 15; ++i) {
        rl += 2;
        rr -= 1;
        rm += (long)(i * 5 + 1);
        ra[3] ^= (i * 9 + 7);
        exp += rl + rm * 2 + rr + (long)ra[3] + (long)ra[i % 6];
    }

    if (got != exp) {
        printf("FAIL 06_escaped_array_and_struct_field got=%ld exp=%ld\n", got, exp);
        return 1;
    }

    printf("OK 06_escaped_array_and_struct_field checksum=0x%016llx\n",
           (unsigned long long)got);
    return 0;
}
