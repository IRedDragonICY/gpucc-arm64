/*
 * Brutal differential torture suite for gpucc-arm64:
 * Targets silent miscompilation bugs across -O0 / -O1 / -O2 / -O3
 * and AArch64 lowering edge cases.
 */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static int g_fails = 0;

#define CHECK_EQ(name, got, exp) do { \
    long long _g = (long long)(got); \
    long long _e = (long long)(exp); \
    if (_g != _e) { \
        printf("FAIL %-36s got=%lld exp=%lld\n", (name), _g, _e); \
        g_fails++; \
    } \
} while (0)

#define CHECK_UEQ(name, got, exp) do { \
    unsigned long long _g = (unsigned long long)(got); \
    unsigned long long _e = (unsigned long long)(exp); \
    if (_g != _e) { \
        printf("FAIL %-36s got=0x%llx exp=0x%llx\n", (name), _g, _e); \
        g_fails++; \
    } \
} while (0)

/* 1. -O3 unrolling edge trip counts: n = -5..17 */
static int sum_array(const int *a, int n) {
    int s = 0;
    for (int i = 0; i < n; i++) {
        s += a[i];
    }
    return s;
}

/* 2. -O3 unrolling trap: n modified inside loop */
static int loop_modifies_bound(const int *a, int n) {
    int s = 0;
    for (int i = 0; i < n; i++) {
        s += a[i];
        if (a[i] == 7) n = i + 2;
    }
    return s;
}

/* 3. -O3 unrolling trap: i modified inside loop */
static int loop_modifies_index(const int *a, int n) {
    int s = 0;
    for (int i = 0; i < n; i++) {
        s += a[i];
        if ((a[i] & 3) == 1) i++;
    }
    return s;
}

/* 4. -O3 unrolling trap: early break / continue / return */
static int loop_early_exit(const int *a, int n, int stop_val) {
    int s = 0;
    for (int i = 0; i < n; i++) {
        if ((a[i] & 1) == 0) continue;
        if (a[i] == stop_val) break;
        s += a[i] * 3;
    }
    return s;
}

static int loop_early_return(const int *a, int n, int target) {
    for (int i = 0; i < n; i++) {
        if (a[i] == target) return i;
    }
    return -1;
}

/* 5. -O3 unrolling trap: aliasing / loop-carried dependency */
static void prefix_sum_inplace(int *a, int n) {
    for (int i = 1; i < n; i++) {
        a[i] = a[i] + a[i - 1];
    }
}

static void shift_overlap(int *dst, const int *src, int n) {
    for (int i = 0; i < n; i++) {
        dst[i] = src[i] + 1;
    }
}

/* 6. -O3 unrolling trap: unsigned & narrow loop indices */
static unsigned int sum_u32(const unsigned int *a, unsigned int n) {
    unsigned int s = 0;
    for (unsigned int i = 0; i < n; i++) {
        s += a[i] ^ (i * 17u);
    }
    return s;
}

static int sum_i8(const int *a, int8_t n) {
    int s = 0;
    for (int8_t i = 0; i < n; i++) {
        s += a[i];
    }
    return s;
}

/* 7. -O3 unrolling trap: side effect & static counter inside loop */
static int bump_static(int x) {
    static int c = 0;
    c += x;
    return c;
}

static int loop_with_call(int n) {
    int s = 0;
    for (int i = 0; i < n; i++) {
        s += bump_static(i + 1);
    }
    return s;
}

/* 8. -O2 leaf regalloc trap: many hot locals + address-taken local */
static void mutate_ptr(int *p) {
    *p = (*p * 3) + 7;
}

static int leaf_many_locals(int x) {
    int a = x + 1, b = x + 2, c = x + 3, d = x + 4;
    int e = x + 5, f = x + 6, g = x + 7, h = x + 8;
    int k = x + 9, m = x + 10;
    for (int i = 0; i < 8; i++) {
        a += b ^ i;
        b += c - i;
        c += d + (a & 7);
        d += e ^ (b & 15);
        e += f + (c & 3);
        f += g - (d & 7);
        g += h ^ (e & 31);
        h += k + (f & 15);
        k += m - (g & 7);
        m += a ^ (h & 3);
    }
    return a + b + c + d + e + f + g + h + k + m;
}

static int nonleaf_addr_taken(int x) {
    int a = x + 1;
    int b = x + 2;
    int c = x + 3;
    int d = x + 4;
    int *pa = &a;
    for (int i = 0; i < 5; i++) {
        mutate_ptr(pa);
        b += a;
        c ^= b;
        d += c - a;
    }
    return a + b + c + d;
}

/* 9. -O1 strength reduction & signed/unsigned arithmetic traps */
static int64_t arith_torture(int64_t x, int64_t y) {
    int64_t r = 0;
    r += x * 0;
    r += x * 1;
    r += x * 2;
    r += x * 4;
    r += x * 8;
    r += x * 16;
    r += x * -2;
    r += x * -4;
    r += x * -8;
    r += (x / (y | 1)) * 3;
    r += (x % (y | 1)) * 5;
    return r;
}

static uint64_t shift_torture(uint64_t u, int64_t s) {
    uint64_t r = 0;
    r ^= (u << 0) ^ (u >> 0);
    r ^= (u << 1) ^ (u >> 1);
    r ^= (u << 31) ^ (u >> 31);
    r ^= (u << 63) ^ (u >> 63);
    r ^= (uint64_t)(s >> 1);
    r ^= (uint64_t)(s >> 31);
    r ^= (uint64_t)(s >> 63);
    return r;
}

/* 10. Deep expression tree (stresses -O1 expression stack pool spill) */
static int64_t deep_expr(int64_t a, int64_t b, int64_t c, int64_t d,
                         int64_t e, int64_t f, int64_t g, int64_t h) {
    return (((a + b) * (c - d)) + ((e ^ f) * (g + h)))
         - (((a * c) - (b * d)) ^ ((e + g) * (f - h)))
         + (((a - e) + (b - f)) * ((c + g) - (d + h)));
}

/* 11. 10-argument function (stack args on both x86-64 and AArch64!) */
static int64_t ten_args(int64_t a0, int64_t a1, int64_t a2, int64_t a3,
                        int64_t a4, int64_t a5, int64_t a6, int64_t a7,
                        int64_t a8, int64_t a9) {
    return a0*1 + a1*2 + a2*3 + a3*5 + a4*7 + a5*11 + a6*13 + a7*17 + a8*19 + a9*23;
}

/* 12. Switch with negative cases & fallthrough */
static int switch_torture(int v) {
    int acc = 0;
    switch (v) {
        case -10: acc += 100; /* fallthrough */
        case -1:  acc += 20; break;
        case 0:   acc += 1; break;
        case 1:
        case 2:   acc += 7; /* fallthrough */
        case 3:   acc += 11; break;
        default:  acc -= v; break;
    }
    return acc;
}

/* 13. Structs, unions, bitfields, pointer arithmetic */
struct PackedLike {
    int8_t  a;
    int16_t b;
    int32_t c;
    int64_t d;
    unsigned int bf1 : 5;
    unsigned int bf2 : 11;
    int bf3 : 6;
};

static int64_t struct_torture(void) {
    struct PackedLike s[4];
    memset(s, 0, sizeof(s));
    for (int i = 0; i < 4; i++) {
        s[i].a = (int8_t)(-50 + i * 30);
        s[i].b = (int16_t)(-1000 + i * 700);
        s[i].c = -100000 + i * 77777;
        s[i].d = (int64_t)i * 10000000000LL - 5000000000LL;
        s[i].bf1 = (unsigned int)(i * 7 + 3);
        s[i].bf2 = (unsigned int)(i * 300 + 17);
        s[i].bf3 = -10 + i * 5;
    }
    struct PackedLike copy = s[2];
    int64_t sum = 0;
    for (int i = 0; i < 4; i++) {
        sum += s[i].a + s[i].b + s[i].c + (s[i].d >> 16) + (int)s[i].bf1 + (int)s[i].bf2 + s[i].bf3;
    }
    sum += copy.a + copy.b + copy.c + (copy.d >> 16) + (int)copy.bf1 + (int)copy.bf2 + copy.bf3;
    return sum;
}

/* 14. Float/double arithmetic, comparisons, conversions */
static int fp_torture(void) {
    double a = 1.5, b = -2.25, c = 0.0;
    double d = a * b + 10.0 / 4.0; /* -3.375 + 2.5 = -0.875 */
    int res = 0;
    if (d < 0.0 && d > -1.0) res += 1;
    if (c == -0.0) res += 2;
    float f = (float)d * 8.0f; /* -7.0f */
    if ((int)f == -7) res += 4;
    double sum = 0.0;
    for (int i = 1; i <= 16; i++) sum += 1.0 / (double)(1 << (i & 3));
    if ((int)(sum * 16.0) == 120) res += 8; /* 4*(1+0.5+0.25+0.125) = 7.5 -> *16 = 120 */
    return res;
}

/* 15. Function pointer table + recursion */
typedef int (*op_fn)(int, int);
static int op_add(int a, int b) { return a + b; }
static int op_sub(int a, int b) { return a - b; }
static int op_mul(int a, int b) { return a * b; }
static int op_xor(int a, int b) { return a ^ b; }

static int fnptr_torture(void) {
    op_fn ops[4] = { op_add, op_sub, op_mul, op_xor };
    int acc = 13;
    for (int i = 0; i < 16; i++) {
        acc = ops[i & 3](acc, i + 3);
    }
    return acc;
}

/* 16. Volatile side-effect ordering */
static int volatile_torture(void) {
    volatile int v = 0;
    for (int i = 0; i < 10; i++) {
        v = v + i;
    }
    return v;
}

/* 17. Nested loops (inner + outer unrolling interaction) */
static int nested_unroll_torture(int n, int m) {
    int s = 0;
    for (int i = 0; i < n; i++) {
        for (int j = 0; j < m; j++) {
            s += (i * 3 + j) ^ (i - j);
        }
    }
    return s;
}

int main(void) {
    int arr[20];
    for (int i = 0; i < 20; i++) arr[i] = i + 1;

    /* 1. Edge trip counts */
    CHECK_EQ("sum_n_neg5", sum_array(arr, -5), 0);
    CHECK_EQ("sum_n_0",    sum_array(arr, 0),  0);
    CHECK_EQ("sum_n_1",    sum_array(arr, 1),  1);
    CHECK_EQ("sum_n_2",    sum_array(arr, 2),  3);
    CHECK_EQ("sum_n_3",    sum_array(arr, 3),  6);
    CHECK_EQ("sum_n_4",    sum_array(arr, 4),  10);
    CHECK_EQ("sum_n_5",    sum_array(arr, 5),  15);
    CHECK_EQ("sum_n_7",    sum_array(arr, 7),  28);
    CHECK_EQ("sum_n_17",   sum_array(arr, 17), 153);

    /* 2. Loop modifying bound */
    CHECK_EQ("mod_bound", loop_modifies_bound(arr, 20), 1+2+3+4+5+6+7+8);

    /* 3. Loop modifying index */
    /* i=0(a=1,skip1)->i=2(a=3)->i=3(a=4)->i=4(a=5,skip5)->i=6(a=7)->i=7(a=8)->i=8(a=9,skip9)->i=10(a=11) */
    CHECK_EQ("mod_index", loop_modifies_index(arr, 12), 1+3+4+5+7+8+9+11+12);

    /* 4. Early break/continue/return */
    CHECK_EQ("early_exit", loop_early_exit(arr, 20, 11), (1+3+5+7+9)*3);
    CHECK_EQ("early_ret_hit",  loop_early_return(arr, 20, 13), 12);
    CHECK_EQ("early_ret_miss", loop_early_return(arr, 20, 99), -1);

    /* 5. Aliasing & loop-carried dependency */
    int pfx[10] = {1,2,3,4,5,6,7,8,9,10};
    prefix_sum_inplace(pfx, 10);
    CHECK_EQ("prefix_sum_9", pfx[9], 55);
    int ovl[10] = {10,20,30,40,50,60,70,80,90,100};
    shift_overlap(ovl + 1, ovl, 9);
    CHECK_EQ("overlap_9", ovl[9], 19);

    /* 6. Unsigned & int8 loop indices */
    unsigned int uarr[13];
    for (unsigned int i = 0; i < 13; i++) uarr[i] = i * 100u + 7u;
    unsigned int uexp = 0;
    for (unsigned int i = 0; i < 13; i++) uexp += (i * 100u + 7u) ^ (i * 17u);
    CHECK_UEQ("sum_u32", sum_u32(uarr, 13), uexp);
    CHECK_EQ("sum_i8", sum_i8(arr, 11), 66);

    /* 7. Side effects & static counter */
    CHECK_EQ("loop_call_9", loop_with_call(9), 165); /* sum_{k=1..9} k*(k+1)/2 = 165 */

    /* 8. Leaf regalloc & address-taken */
    printf("REF_LEAF=%d\n", leaf_many_locals(7));
    printf("REF_NONLEAF=%d\n", nonleaf_addr_taken(5));

    /* 9. Strength reduction & shifts */
    printf("REF_ARITH=%lld\n", (long long)arith_torture(-12345, 7));
    printf("REF_SHIFT=%llu\n", (unsigned long long)shift_torture(0xFEDCBA9876543210ULL, -0x123456789ABCDEF0LL));

    /* 10. Deep expression tree */
    printf("REF_DEEP=%lld\n", (long long)deep_expr(3, -5, 7, 11, -13, 17, 19, -23));

    /* 11. 10 arguments */
    CHECK_EQ("ten_args", ten_args(1,2,3,4,5,6,7,8,9,10),
             1*1+2*2+3*3+4*5+5*7+6*11+7*13+8*17+9*19+10*23);

    /* 12. Switch */
    CHECK_EQ("sw_-10", switch_torture(-10), 120);
    CHECK_EQ("sw_-1",  switch_torture(-1),  20);
    CHECK_EQ("sw_0",   switch_torture(0),   1);
    CHECK_EQ("sw_1",   switch_torture(1),   18);
    CHECK_EQ("sw_3",   switch_torture(3),   11);
    CHECK_EQ("sw_42",  switch_torture(42),  -42);

    /* 13. Structs & bitfields */
    printf("REF_STRUCT=%lld\n", (long long)struct_torture());

    /* 14. FP */
    CHECK_EQ("fp_torture", fp_torture(), 15);

    /* 15. Function pointers */
    printf("REF_FNPTR=%d\n", fnptr_torture());

    /* 16. Volatile */
    CHECK_EQ("volatile", volatile_torture(), 45);

    /* 17. Nested loops */
    printf("REF_NESTED=%d\n", nested_unroll_torture(13, 11));

    if (g_fails == 0) {
        printf("OPT_TORTURE_PASS\n");
        return 0;
    }
    printf("OPT_TORTURE_FAIL (%d failures)\n", g_fails);
    return 1;
}
