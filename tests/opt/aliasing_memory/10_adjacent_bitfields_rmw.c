// Adjacent bitfields RMW interleaving & neighbor field isolation.
// Coalescing or widening stores must never clobber adjacent bitfields or `neighbor`.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

struct PackedBits {
    unsigned a : 3;
    unsigned b : 5;
    unsigned c : 11;
    unsigned d : 13;
    int      neighbor;
    int      sa : 5;
    int      sb : 11;
    unsigned tail : 7;
};

#if defined(__GNUC__) && !defined(__clang__)
#define OPT_NOINLINE __attribute__((noinline, noipa))
#else
#define OPT_NOINLINE __attribute__((noinline))
#endif

OPT_NOINLINE
static void update_a_and_c(struct PackedBits *p, unsigned va, unsigned vc) {
    p->a = va;
    p->c = vc;
}

OPT_NOINLINE
static void update_b_d_and_neighbor(struct PackedBits *p, struct PackedBits *alias_p,
                                    unsigned vb, unsigned vd, int nb) {
    p->b = vb;
    alias_p->neighbor += nb;
    p->d = vd;
}

__attribute__((noinline))
static int64_t torture_bitfields(struct PackedBits *p, int n) {
    int64_t acc = 0;
    for (int i = 0; i < n; ++i) {
        update_a_and_c(p, (unsigned)(i & 7), (unsigned)((i * 73 + 19) & 0x7FF));
        update_b_d_and_neighbor(p, p, (unsigned)((i * 3 + 1) & 0x1F),
                                (unsigned)((i * 251 + 7) & 0x1FFF), i * 2 - 5);
        p->sa = (i % 31) - 15;
        p->sb = (i * 37 % 1000) - 500;
        p->tail = (unsigned)((i * 11) & 0x7F);
        acc += (int64_t)p->a + (int64_t)p->b * 8 + (int64_t)p->c * 256
             + (int64_t)p->d + (int64_t)p->neighbor + (int64_t)p->sa * 17
             + (int64_t)p->sb + (int64_t)p->tail;
    }
    return acc;
}

int main(void) {
    struct PackedBits s;
    s.a = 5;
    s.b = 29;
    s.c = 1900;
    s.d = 7777;
    s.neighbor = 42000 * g_seed;
    s.sa = -16;
    s.sb = -1024;
    s.tail = 99;

    update_a_and_c(&s, 3, 1025);
    if (s.a != 3 || s.b != 29 || s.c != 1025 || s.d != 7777 || s.neighbor != 42000 ||
        s.sa != -16 || s.sb != -1024 || s.tail != 99) {
        printf("FAIL 10_adjacent_bitfields_rmw initial check a=%u b=%u c=%u d=%u nb=%d sa=%d sb=%d\n",
               s.a, s.b, s.c, s.d, s.neighbor, s.sa, s.sb);
        return 1;
    }

    int64_t r = torture_bitfields(&s, 40);
    // Final iteration i = 39 checks:
    // a = 39 & 7 = 7, b = (118) & 31 = 22, c = (39*73+19)&2047 = 2866&2047 = 818,
    // d = (39*251+7)&8191 = 9796&8191 = 1604, sa = (39%31)-15 = -7, sb = (1443%1000)-500 = -57
    if (s.a != 7 || s.b != 22 || s.c != 818 || s.d != 1604 || s.sa != -7 || s.sb != -57) {
        printf("FAIL 10_adjacent_bitfields_rmw final state mismatch\n");
        return 2;
    }

    printf("OK 10_adjacent_bitfields_rmw checksum=0x%016llx\n", (unsigned long long)r);
    return 0;
}
