// FLAGS: -std=c11
/* Curated System V AMD64 Cross-ABI Case 34 callee: C11 Nested Anonymous Structs/Unions + Bitfields */
#include "abi_common.h"

#define CHECK_EQ(label, expr, exp, fmt, cast_t) do { \
    g_abi_checks++; \
    if ((expr) != (exp)) { \
        fprintf(stderr, "ABI_FAIL case=34 side=callee param=%s expected=" fmt " actual=" fmt "\n", \
                (label), (cast_t)(exp), (cast_t)(expr)); \
        exit(1); \
    } \
} while (0)

static void verify_a1(const char *pfx, AnonIntSse16 a) {
    (void)pfx;
    CHECK_EQ("a.tag", a.tag, -321, "%d", int);
    CHECK_EQ("a.bf_lo", a.bf_lo, 23u, "%u", unsigned int);
    CHECK_EQ("a.bf_hi", a.bf_hi, -411, "%d", int);
    CHECK_EQ("a.seq", a.seq, 10203040, "%d", int);
    CHECK_EQ("a.d_metric", a.d_metric, 64.375, "%.6f", double);
}

static void verify_s1(const char *pfx, AnonSseInt16 s) {
    (void)pfx;
    CHECK_EQ("s.fx", s.fx, -12.25f, "%.6f", double);
    CHECK_EQ("s.fy", s.fy, 38.5f, "%.6f", double);
    CHECK_EQ("s.mode", s.mode, 5u, "%u", unsigned int);
    CHECK_EQ("s.delta", s.delta, -1999, "%d", int);
    CHECK_EQ("s.flags", s.flags, 0xBEEFu, "%u", unsigned int);
    CHECK_EQ("s.id_i32", s.id_i32, -7654321, "%d", int);
}

AnonIntSse16 abi_anon_int_sse(AnonIntSse16 a, AnonSseInt16 b, double scale, int32_t bias) {
    verify_a1("int_sse.a", a);
    verify_s1("int_sse.b", b);
    CHECK_EQ("scale", scale, -2.5, "%.6f", double);
    CHECK_EQ("bias", bias, 99, "%d", int);

    AnonIntSse16 out = { 0 };
    out.tag = 777;
    out.bf_lo = 19u;
    out.bf_hi = -712;
    out.seq = -33445566;
    out.f_lo = 15.75f;
    out.f_hi = -28.125f;
    return out;
}

AnonSseInt16 abi_anon_sse_int(int32_t k0, AnonSseInt16 s, AnonIntSse16 m, AnonSseInt16 *inout) {
    CHECK_EQ("k0", k0, 42, "%d", int);
    verify_s1("sse_int.s", s);
    verify_a1("sse_int.m", m);
    verify_s1("sse_int.inout", *inout);

    inout->fx = 100.5f;
    inout->fy = -200.25f;
    inout->mode = 6u;
    inout->delta = 2345;
    inout->flags = 0xCAFEu;
    inout->id_i32 = 1357911;

    AnonSseInt16 out = { 0 };
    out.fx = -7.875f;
    out.fy = 9.125f;
    out.mode = 3u;
    out.delta = -3111;
    out.flags = 0x1234u;
    out.id_u32 = 0x89ABCDEFu;
    return out;
}

AnonLarge32 abi_anon_large_mem(AnonIntSse16 reg_a, AnonLarge32 byval, AnonLarge32 *byptr, AnonSseInt16 reg_b) {
    verify_a1("large.reg_a", reg_a);
    verify_s1("large.reg_b", reg_b);

    CHECK_EQ("byval.magic", byval.magic, 0x13572468, "%d", int);
    CHECK_EQ("byval.a_bits", byval.a_bits, 109u, "%u", unsigned int);
    CHECK_EQ("byval.b_bits", byval.b_bits, -180, "%d", int);
    CHECK_EQ("byval.c_bits", byval.c_bits, 54321u, "%u", unsigned int);
    CHECK_EQ("byval.weight", byval.weight, -512.0625, "%.6f", double);
    CHECK_EQ("byval.leaf_x", byval.leaf_x, 445566, "%d", int);
    CHECK_EQ("byval.leaf_y", byval.leaf_y, -778899, "%d", int);
    CHECK_EQ("byval.footer", byval.footer, 0x0123456789ABCDEFLL, "%lld", long long);

    CHECK_EQ("byptr.a_bits", byptr->a_bits, 109u, "%u", unsigned int);
    CHECK_EQ("byptr.b_bits", byptr->b_bits, -180, "%d", int);
    byptr->a_bits = 44u;
    byptr->b_bits = 127;
    byptr->leaf_x = -111222;
    byptr->leaf_y = 333444;

    AnonLarge32 out = { 0 };
    out.magic = -90807060;
    out.a_bits = 91u;
    out.b_bits = -215;
    out.c_bits = 40001u;
    out.weight = 256.875;
    out.leaf_x = 909090;
    out.leaf_y = -808080;
    out.footer = -9182736455463728LL;
    return out;
}
