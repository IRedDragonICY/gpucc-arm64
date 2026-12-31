// Struct copy assignment: self-assignment (*dst = *src when dst == src) and chained copies.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

struct Small12 {
    int32_t a;
    int32_t b;
    int32_t c;
};

struct Med24 {
    int64_t x;
    int64_t y;
    int32_t z;
    int32_t w;
};

struct Big64 {
    uint64_t lanes[8];
};

__attribute__((noinline))
static void copy_small(struct Small12 *dst, const struct Small12 *src) {
    *dst = *src;
}

__attribute__((noinline))
static void copy_med(struct Med24 *dst, const struct Med24 *src) {
    *dst = *src;
}

__attribute__((noinline))
static void rotate_big3(struct Big64 *a, struct Big64 *b, struct Big64 *c) {
    struct Big64 tmp = *a;
    *a = *b;
    *b = *c;
    *c = tmp;
    // Self-copy must be a safe no-op (not UB! Compiler must not emit overlapping invalid copy)
    *a = *a;
}

int main(void) {
    int s = g_seed;
    struct Small12 s1 = {11 * s, -22 * s, 33 * s};
    copy_small(&s1, &s1);
    if (s1.a != 11 || s1.b != -22 || s1.c != 33) {
        printf("FAIL 11_struct_copy_self_and_chain small self-copy\n");
        return 1;
    }

    struct Med24 m1 = {1000LL * s, -2000LL * s, 77, 88};
    struct Med24 m2 = {3000LL, 4000LL, -9, 12};
    copy_med(&m1, &m1);
    if (m1.x != 1000LL || m1.y != -2000LL || m1.z != 77 || m1.w != 88) {
        printf("FAIL 11_struct_copy_self_and_chain med self-copy\n");
        return 2;
    }
    copy_med(&m2, &m1);
    if (m2.x != 1000LL || m2.y != -2000LL || m2.z != 77 || m2.w != 88) {
        printf("FAIL 11_struct_copy_self_and_chain med copy\n");
        return 3;
    }

    struct Big64 b1, b2, b3;
    for (int i = 0; i < 8; ++i) {
        b1.lanes[i] = (uint64_t)(i + 1) * 0x1111ULL;
        b2.lanes[i] = (uint64_t)(i + 1) * 0x2222ULL;
        b3.lanes[i] = (uint64_t)(i + 1) * 0x3333ULL;
    }
    rotate_big3(&b1, &b2, &b3);
    uint64_t cks = (uint64_t)(uint32_t)s1.a ^ (uint64_t)m2.x;
    for (int i = 0; i < 8; ++i) {
        if (b1.lanes[i] != (uint64_t)(i + 1) * 0x2222ULL ||
            b2.lanes[i] != (uint64_t)(i + 1) * 0x3333ULL ||
            b3.lanes[i] != (uint64_t)(i + 1) * 0x1111ULL) {
            printf("FAIL 11_struct_copy_self_and_chain big64 lane %d\n", i);
            return 4;
        }
        cks = cks * 33ULL + b1.lanes[i] + b2.lanes[i] + b3.lanes[i];
    }

    printf("OK 11_struct_copy_self_and_chain checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
