#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

// ============================================================
// Adversarial Auto-Vectorizer & Instruction Scheduler Torture
// ============================================================

__attribute__((noinline))
void vadd_i32(int32_t *dst, const int32_t *a, const int32_t *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = a[i] + b[i];
}

__attribute__((noinline))
void vsub_i32(int32_t *dst, const int32_t *a, const int32_t *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = a[i] - b[i];
}

__attribute__((noinline))
void vmul_i32(int32_t *dst, const int32_t *a, const int32_t *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = a[i] * b[i];
}

__attribute__((noinline))
void vxor_i32(int32_t *dst, const int32_t *a, const int32_t *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = a[i] ^ b[i];
}

__attribute__((noinline))
void vadd_scalar_i32(int32_t *dst, const int32_t *a, int32_t c, int n) {
    for (int i = 0; i < n; i++) dst[i] = a[i] + c;
}

__attribute__((noinline))
void vmul_scalar_i32(int32_t *dst, const int32_t *a, int32_t c, int n) {
    for (int i = 0; i < n; i++) dst[i] = a[i] * c;
}

__attribute__((noinline))
int32_t vsum_i32(const int32_t *a, int n) {
    int32_t s = 0;
    for (int i = 0; i < n; i++) s += a[i];
    return s;
}

__attribute__((noinline))
void vadd_f32(float *dst, const float *a, const float *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = a[i] + b[i];
}

__attribute__((noinline))
void vsub_f32(float *dst, const float *a, const float *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = a[i] - b[i];
}

__attribute__((noinline))
void vmul_f32(float *dst, const float *a, const float *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = a[i] * b[i];
}

__attribute__((noinline))
void vadd_f64(double *dst, const double *a, const double *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = a[i] + b[i];
}

__attribute__((noinline))
void vmul_f64(double *dst, const double *a, const double *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = a[i] * b[i];
}

// Scheduler trap 1: overflow builtins interleaved with heavy loads/stores/ALU
__attribute__((noinline))
int sched_overflow_trap(const uint64_t *a, const uint64_t *b, uint64_t *out) {
    uint64_t x0 = a[0], y0 = b[0];
    uint64_t x1 = a[1], y1 = b[1];
    uint64_t r0 = 0, r1 = 0;
    int64_t sr2 = 0;
    int o0 = __builtin_add_overflow(x0, y0, &r0);
    uint64_t t0 = x1 * 3ULL + 7ULL;
    int o1 = __builtin_sub_overflow(x1, y1, &r1);
    uint64_t t1 = y0 ^ 0x55AA55AA55AA55AAULL;
    int o2 = __builtin_mul_overflow((int64_t)x0, (int64_t)y1, &sr2);
    out[0] = r0 ^ t0;
    out[1] = r1 ^ t1;
    out[2] = (uint64_t)sr2;
    return (o0 << 2) | (o1 << 1) | o2;
}

// Scheduler trap 2: address-taken local stack slot aliasing
__attribute__((noinline))
int sched_stack_alias_trap(int v) {
    int local_a = v + 10;
    int local_b = v + 20;
    int *p = &local_a;
    int r0 = local_a;
    *p = v * 3 + 7;
    int r1 = local_a;
    local_b += r0;
    *p += 5;
    int r2 = local_a;
    return r0 + r1 * 2 + r2 * 3 + local_b * 5;
}

static int failures = 0;

static void check_eq_i32(const char *name, int n, const int32_t *got, const int32_t *exp) {
    for (int i = 0; i < n; i++) {
        if (got[i] != exp[i]) {
            printf("FAIL %s (n=%d) at i=%d: got=%d exp=%d\n", name, n, i, got[i], exp[i]);
            failures++;
            return;
        }
    }
}

__attribute__((noinline))
void vadd_u8(uint8_t *dst, const uint8_t *a, const uint8_t *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = (uint8_t)(a[i] + b[i]);
}

__attribute__((noinline))
void vsub_u8(uint8_t *dst, const uint8_t *a, const uint8_t *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = (uint8_t)(a[i] - b[i]);
}

__attribute__((noinline))
void vxor_u8(uint8_t *dst, const uint8_t *a, const uint8_t *b, int n) {
    for (int i = 0; i < n; i++) dst[i] = (uint8_t)(a[i] ^ b[i]);
}

__attribute__((noinline))
void vxor_const_u8(uint8_t *dst, const uint8_t *src, int n) {
    for (int i = 0; i < n; i++) dst[i] = (uint8_t)(src[i] ^ 0x5Au);
}

__attribute__((noinline))
void vcopy_u8(uint8_t *dst, const uint8_t *src, int n) {
    for (int i = 0; i < n; i++) dst[i] = src[i];
}

__attribute__((noinline))
void vfill_u8(uint8_t *dst, uint8_t val, int n) {
    for (int i = 0; i < n; i++) dst[i] = val;
}

__attribute__((noinline))
void vzero_u8(uint8_t *dst, int n) {
    for (int i = 0; i < n; i++) dst[i] = 0;
}

__attribute__((noinline))
uint64_t pair_sum_copy_u64(uint64_t *dst, const uint64_t *src) {
    uint64_t a0 = src[0], a1 = src[1], a2 = src[2], a3 = src[3];
    dst[0] = a0 + 1ULL;
    dst[1] = a1 + 2ULL;
    dst[2] = a2 + 3ULL;
    dst[3] = a3 + 4ULL;
    return a0 ^ a1 ^ a2 ^ a3;
}

static void check_eq_u8(const char *name, int n, const uint8_t *got, const uint8_t *exp) {
    for (int i = 0; i < n; i++) {
        if (got[i] != exp[i]) {
            printf("FAIL %s (n=%d) at i=%d: got=0x%02x exp=0x%02x\n", name, n, i, got[i], exp[i]);
            failures++;
            return;
        }
    }
}

static void check_eq_f32(const char *name, int n, const float *got, const float *exp) {
    for (int i = 0; i < n; i++) {
        uint32_t ug = 0, ue = 0;
        memcpy(&ug, &got[i], 4);
        memcpy(&ue, &exp[i], 4);
        if (ug != ue) {
            printf("FAIL %s (n=%d) at i=%d: got=%f(0x%x) exp=%f(0x%x)\n", name, n, i, got[i], ug, exp[i], ue);
            failures++;
            return;
        }
    }
}

static void check_eq_f64(const char *name, int n, const double *got, const double *exp) {
    for (int i = 0; i < n; i++) {
        uint64_t ug = 0, ue = 0;
        memcpy(&ug, &got[i], 8);
        memcpy(&ue, &exp[i], 8);
        if (ug != ue) {
            printf("FAIL %s (n=%d) at i=%d: got=%f exp=%f\n", name, n, i, got[i], exp[i]);
            failures++;
            return;
        }
    }
}

int main(void) {
    static const int ns[] = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 15, 16, 17, 31, 32, 33, 257, 1023};
    int num_ns = (int)(sizeof(ns) / sizeof(ns[0]));

    int32_t *a = (int32_t *)malloc(1024 * sizeof(int32_t));
    int32_t *b = (int32_t *)malloc(1024 * sizeof(int32_t));
    int32_t *dst = (int32_t *)malloc(1024 * sizeof(int32_t));
    int32_t *ref = (int32_t *)malloc(1024 * sizeof(int32_t));
    float *fa = (float *)malloc(1024 * sizeof(float));
    float *fb = (float *)malloc(1024 * sizeof(float));
    float *fdst = (float *)malloc(1024 * sizeof(float));
    float *fref = (float *)malloc(1024 * sizeof(float));
    double *da = (double *)malloc(1024 * sizeof(double));
    double *db = (double *)malloc(1024 * sizeof(double));
    double *ddst = (double *)malloc(1024 * sizeof(double));
    double *dref = (double *)malloc(1024 * sizeof(double));

    uint32_t rng = 0xCAFEBABEu;
    for (int i = 0; i < 1024; i++) {
        rng = rng * 1664525u + 1013904223u;
        a[i] = (int32_t)rng;
        rng = rng * 1664525u + 1013904223u;
        b[i] = (int32_t)rng;
        fa[i] = (float)((a[i] % 1000) * 0.25f);
        fb[i] = (float)((b[i] % 1000) * -0.125f);
        da[i] = (double)((a[i] % 10000) * 0.0625);
        db[i] = (double)((b[i] % 10000) * -0.03125);
    }

    // 1. Elementwise & Reduction across all edge trip counts
    for (int t = 0; t < num_ns; t++) {
        int n = ns[t];
        memset(dst, 0xCC, 1024 * sizeof(int32_t));
        vadd_i32(dst, a, b, n);
        for (int i = 0; i < n; i++) ref[i] = (int32_t)((uint32_t)a[i] + (uint32_t)b[i]);
        check_eq_i32("vadd_i32", n, dst, ref);

        vsub_i32(dst, a, b, n);
        for (int i = 0; i < n; i++) ref[i] = (int32_t)((uint32_t)a[i] - (uint32_t)b[i]);
        check_eq_i32("vsub_i32", n, dst, ref);

        vmul_i32(dst, a, b, n);
        for (int i = 0; i < n; i++) ref[i] = (int32_t)((uint32_t)a[i] * (uint32_t)b[i]);
        check_eq_i32("vmul_i32", n, dst, ref);

        vxor_i32(dst, a, b, n);
        for (int i = 0; i < n; i++) ref[i] = a[i] ^ b[i];
        check_eq_i32("vxor_i32", n, dst, ref);

        vadd_scalar_i32(dst, a, 1234567, n);
        for (int i = 0; i < n; i++) ref[i] = (int32_t)((uint32_t)a[i] + 1234567u);
        check_eq_i32("vadd_scalar_i32", n, dst, ref);

        vmul_scalar_i32(dst, a, -37, n);
        for (int i = 0; i < n; i++) ref[i] = (int32_t)((uint32_t)a[i] * (uint32_t)(-37));
        check_eq_i32("vmul_scalar_i32", n, dst, ref);

        int32_t got_s = vsum_i32(a, n);
        uint32_t exp_s = 0;
        for (int i = 0; i < n; i++) exp_s += (uint32_t)a[i];
        if (got_s != (int32_t)exp_s) {
            printf("FAIL vsum_i32 (n=%d): got=%d exp=%d\n", n, got_s, (int32_t)exp_s);
            failures++;
        }

        vadd_f32(fdst, fa, fb, n);
        for (int i = 0; i < n; i++) fref[i] = fa[i] + fb[i];
        check_eq_f32("vadd_f32", n, fdst, fref);

        vsub_f32(fdst, fa, fb, n);
        for (int i = 0; i < n; i++) fref[i] = fa[i] - fb[i];
        check_eq_f32("vsub_f32", n, fdst, fref);

        vmul_f32(fdst, fa, fb, n);
        for (int i = 0; i < n; i++) fref[i] = fa[i] * fb[i];
        check_eq_f32("vmul_f32", n, fdst, fref);

        vadd_f64(ddst, da, db, n);
        for (int i = 0; i < n; i++) dref[i] = da[i] + db[i];
        check_eq_f64("vadd_f64", n, ddst, dref);

        vmul_f64(ddst, da, db, n);
        for (int i = 0; i < n; i++) dref[i] = da[i] * db[i];
        check_eq_f64("vmul_f64", n, ddst, dref);
    }

    // 2. Runtime Alias Overlap Traps (in-place + forward +1/+2/+3 + backward -1)
    static const int shifts[] = {0, 1, 2, 3, -1};
    for (int s = 0; s < 5; s++) {
        int off = shifts[s];
        int32_t buf_g[64], buf_r[64];
        for (int i = 0; i < 64; i++) { buf_g[i] = i * 13 - 7; buf_r[i] = buf_g[i]; }
        vadd_i32(buf_g + 4 + off, buf_g + 4, b, 37);
        for (int i = 0; i < 37; i++) {
            buf_r[4 + off + i] = (int32_t)((uint32_t)buf_r[4 + i] + (uint32_t)b[i]);
        }
        check_eq_i32("alias_overlap_i32", 64, buf_g, buf_r);
    }

    // 3. Page-Boundary PROT_NONE Guard-Page Test (catches 1-byte OOB read/write!)
    long pgsz = sysconf(_SC_PAGESIZE);
    if (pgsz > 0) {
        uint8_t *m_a = (uint8_t *)mmap(NULL, (size_t)pgsz * 2, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        uint8_t *m_b = (uint8_t *)mmap(NULL, (size_t)pgsz * 2, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        uint8_t *m_d = (uint8_t *)mmap(NULL, (size_t)pgsz * 2, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (m_a != MAP_FAILED && m_b != MAP_FAILED && m_d != MAP_FAILED) {
            mprotect(m_a + pgsz, (size_t)pgsz, PROT_NONE);
            mprotect(m_b + pgsz, (size_t)pgsz, PROT_NONE);
            mprotect(m_d + pgsz, (size_t)pgsz, PROT_NONE);
            static const int gns[] = {1, 2, 3, 4, 5, 7, 15, 17, 33};
            for (int k = 0; k < 9; k++) {
                int n = gns[k];
                int32_t *ga = (int32_t *)(m_a + pgsz - (size_t)n * 4);
                int32_t *gb = (int32_t *)(m_b + pgsz - (size_t)n * 4);
                int32_t *gd = (int32_t *)(m_d + pgsz - (size_t)n * 4);
                for (int i = 0; i < n; i++) { ga[i] = i * 7 + 1; gb[i] = i * 11 - 3; }
                vadd_i32(gd, ga, gb, n);
                for (int i = 0; i < n; i++) {
                    if (gd[i] != ga[i] + gb[i]) { printf("FAIL guard_page n=%d i=%d\n", n, i); failures++; break; }
                }
                int32_t gs = vsum_i32(ga, n);
                int32_t es = 0;
                for (int i = 0; i < n; i++) es += ga[i];
                if (gs != es) { printf("FAIL guard_page_sum n=%d\n", n); failures++; }
            }
            munmap(m_a, (size_t)pgsz * 2);
            munmap(m_b, (size_t)pgsz * 2);
            munmap(m_d, (size_t)pgsz * 2);
        }
    }

    // 4. Scheduler traps
    uint64_t ta[2] = {0xFFFFFFFFFFFFFFF0ULL, 10ULL};
    uint64_t tb[2] = {32ULL, 25ULL};
    uint64_t tout[3] = {0, 0, 0};
    int ov = sched_overflow_trap(ta, tb, tout);
    if (ov != ((1 << 2) | (1 << 1) | 0)) {
        printf("FAIL sched_overflow_trap ov=%d\n", ov);
        failures++;
    }
    int sa = sched_stack_alias_trap(11);
    // r0=21, local_a=40 -> r1=40, local_b=31+21=52, local_a=45 -> r2=45
    // 21 + 80 + 135 + 260 = 496
    if (sa != 496) {
        printf("FAIL sched_stack_alias_trap got=%d exp=496\n", sa);
        failures++;
    }

    // 5. 16-lane u8 NEON/SSE vectorization (add/sub/xor/xor_const/copy/fill/zero + alias + guard page)
    uint8_t *ba = (uint8_t *)malloc(1024);
    uint8_t *bb = (uint8_t *)malloc(1024);
    uint8_t *bdst = (uint8_t *)malloc(1024);
    uint8_t *bref = (uint8_t *)malloc(1024);
    for (int i = 0; i < 1024; i++) {
        ba[i] = (uint8_t)((i * 37 + 13) & 0xFF);
        bb[i] = (uint8_t)((i * 53 + 211) & 0xFF);
    }
    for (int t = 0; t < num_ns; t++) {
        int n = ns[t];
        vadd_u8(bdst, ba, bb, n);
        for (int i = 0; i < n; i++) bref[i] = (uint8_t)(ba[i] + bb[i]);
        check_eq_u8("vadd_u8", n, bdst, bref);

        vsub_u8(bdst, ba, bb, n);
        for (int i = 0; i < n; i++) bref[i] = (uint8_t)(ba[i] - bb[i]);
        check_eq_u8("vsub_u8", n, bdst, bref);

        vxor_u8(bdst, ba, bb, n);
        for (int i = 0; i < n; i++) bref[i] = (uint8_t)(ba[i] ^ bb[i]);
        check_eq_u8("vxor_u8", n, bdst, bref);

        vxor_const_u8(bdst, ba, n);
        for (int i = 0; i < n; i++) bref[i] = (uint8_t)(ba[i] ^ 0x5Au);
        check_eq_u8("vxor_const_u8", n, bdst, bref);

        vcopy_u8(bdst, ba, n);
        for (int i = 0; i < n; i++) bref[i] = ba[i];
        check_eq_u8("vcopy_u8", n, bdst, bref);

        vfill_u8(bdst, 0xA7u, n);
        for (int i = 0; i < n; i++) bref[i] = 0xA7u;
        check_eq_u8("vfill_u8", n, bdst, bref);

        vzero_u8(bdst, n);
        for (int i = 0; i < n; i++) bref[i] = 0u;
        check_eq_u8("vzero_u8", n, bdst, bref);
    }
    // u8 overlapping memmove-style alias trap (dst = buf + 1, src = buf -> must fall back to scalar!)
    {
        uint8_t og[96], orf[96];
        for (int i = 0; i < 96; i++) og[i] = orf[i] = (uint8_t)(i * 19 + 5);
        vcopy_u8(og + 5, og + 4, 73);
        for (int i = 0; i < 73; i++) orf[5 + i] = orf[4 + i];
        check_eq_u8("alias_overlap_copy_u8", 96, og, orf);

        for (int i = 0; i < 96; i++) og[i] = orf[i] = (uint8_t)(i * 23 + 9);
        vadd_u8(og + 7, og + 4, bb, 73);
        for (int i = 0; i < 73; i++) orf[7 + i] = (uint8_t)(orf[4 + i] + bb[i]);
        check_eq_u8("alias_overlap_add_u8", 96, og, orf);
    }
    // u8 page-boundary PROT_NONE guard-page test
    if (pgsz > 0) {
        uint8_t *ma = (uint8_t *)mmap(NULL, (size_t)pgsz * 2, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        uint8_t *md = (uint8_t *)mmap(NULL, (size_t)pgsz * 2, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (ma != MAP_FAILED && md != MAP_FAILED) {
            mprotect(ma + pgsz, (size_t)pgsz, PROT_NONE);
            mprotect(md + pgsz, (size_t)pgsz, PROT_NONE);
            static const int bns[] = {1, 7, 15, 16, 17, 31, 32, 33, 63};
            for (int k = 0; k < 9; k++) {
                int n = bns[k];
                uint8_t *ga = ma + pgsz - n;
                uint8_t *gd = md + pgsz - n;
                for (int i = 0; i < n; i++) ga[i] = (uint8_t)(i * 11 + 3);
                vxor_const_u8(gd, ga, n);
                for (int i = 0; i < n; i++) {
                    if (gd[i] != (uint8_t)(ga[i] ^ 0x5Au)) { printf("FAIL guard_u8 n=%d i=%d\n", n, i); failures++; break; }
                }
            }
            munmap(ma, (size_t)pgsz * 2);
            munmap(md, (size_t)pgsz * 2);
        }
    }
    // 6. AArch64 LDP/STP pair fusion verification
    {
        uint64_t ps[4] = {0x1122334455667788ULL, 0x99AABBCCDDEEFF00ULL, 0x0F1E2D3C4B5A6978ULL, 0x8796A5B4C3D2E1F0ULL};
        uint64_t pd[4] = {0, 0, 0, 0};
        uint64_t pr = pair_sum_copy_u64(pd, ps);
        uint64_t er = ps[0] ^ ps[1] ^ ps[2] ^ ps[3];
        if (pr != er || pd[0] != ps[0] + 1ULL || pd[1] != ps[1] + 2ULL || pd[2] != ps[2] + 3ULL || pd[3] != ps[3] + 4ULL) {
            printf("FAIL pair_sum_copy_u64\n");
            failures++;
        }
    }
    free(ba); free(bb); free(bdst); free(bref);

    free(a); free(b); free(dst); free(ref);
    free(fa); free(fb); free(fdst); free(fref);
    free(da); free(db); free(ddst); free(dref);

    if (failures == 0) {
        printf("SCHED_VEC_TORTURE: ALL PASSED\n");
        return 0;
    }
    printf("SCHED_VEC_TORTURE: %d FAILED\n", failures);
    return 1;
}
