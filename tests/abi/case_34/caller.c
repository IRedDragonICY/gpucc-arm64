// FLAGS: -std=c11
/* Curated System V AMD64 Cross-ABI Case 34 caller: C11 Nested Anonymous Structs/Unions + Bitfields */
#include "abi_common.h"

int g_abi_checks = 0;

#define CHECK_EQ(label, expr, exp, fmt, cast_t) do { \
    g_abi_checks++; \
    if ((expr) != (exp)) { \
        fprintf(stderr, "ABI_FAIL case=34 side=caller param=%s expected=" fmt " actual=" fmt "\n", \
                (label), (cast_t)(exp), (cast_t)(expr)); \
        exit(1); \
    } \
} while (0)

int main(void) {
    AnonIntSse16 a1 = { 0 };
    a1.tag = -321;
    a1.bf_lo = 23u;
    a1.bf_hi = -411;
    a1.seq = 10203040;
    a1.d_metric = 64.375;

    AnonSseInt16 s1 = { 0 };
    s1.fx = -12.25f;
    s1.fy = 38.5f;
    s1.mode = 5u;
    s1.delta = -1999;
    s1.flags = 0xBEEFu;
    s1.id_i32 = -7654321;

    {
        AnonIntSse16 r1 = abi_anon_int_sse(a1, s1, -2.5, 99);
        CHECK_EQ("r1.tag", r1.tag, 777, "%d", int);
        CHECK_EQ("r1.bf_lo", r1.bf_lo, 19u, "%u", unsigned int);
        CHECK_EQ("r1.bf_hi", r1.bf_hi, -712, "%d", int);
        CHECK_EQ("r1.seq", r1.seq, -33445566, "%d", int);
        CHECK_EQ("r1.f_lo", r1.f_lo, 15.75f, "%.6f", double);
        CHECK_EQ("r1.f_hi", r1.f_hi, -28.125f, "%.6f", double);
    }

    {
        AnonSseInt16 inout = s1;
        AnonSseInt16 r2 = abi_anon_sse_int(42, s1, a1, &inout);
        CHECK_EQ("inout.fx", inout.fx, 100.5f, "%.6f", double);
        CHECK_EQ("inout.fy", inout.fy, -200.25f, "%.6f", double);
        CHECK_EQ("inout.mode", inout.mode, 6u, "%u", unsigned int);
        CHECK_EQ("inout.delta", inout.delta, 2345, "%d", int);
        CHECK_EQ("inout.flags", inout.flags, 0xCAFEu, "%u", unsigned int);
        CHECK_EQ("inout.id_i32", inout.id_i32, 1357911, "%d", int);

        CHECK_EQ("r2.fx", r2.fx, -7.875f, "%.6f", double);
        CHECK_EQ("r2.fy", r2.fy, 9.125f, "%.6f", double);
        CHECK_EQ("r2.mode", r2.mode, 3u, "%u", unsigned int);
        CHECK_EQ("r2.delta", r2.delta, -3111, "%d", int);
        CHECK_EQ("r2.flags", r2.flags, 0x1234u, "%u", unsigned int);
        CHECK_EQ("r2.id_u32", r2.id_u32, 0x89ABCDEFu, "%u", unsigned int);
    }

    {
        AnonLarge32 big = { 0 };
        big.magic = 0x13572468;
        big.a_bits = 109u;
        big.b_bits = -180;
        big.c_bits = 54321u;
        big.weight = -512.0625;
        big.leaf_x = 445566;
        big.leaf_y = -778899;
        big.footer = 0x0123456789ABCDEFLL;

        AnonLarge32 mut = big;
        AnonLarge32 r3 = abi_anon_large_mem(a1, big, &mut, s1);

        CHECK_EQ("mut.a_bits", mut.a_bits, 44u, "%u", unsigned int);
        CHECK_EQ("mut.b_bits", mut.b_bits, 127, "%d", int);
        CHECK_EQ("mut.leaf_x", mut.leaf_x, -111222, "%d", int);
        CHECK_EQ("mut.leaf_y", mut.leaf_y, 333444, "%d", int);

        CHECK_EQ("r3.magic", r3.magic, -90807060, "%d", int);
        CHECK_EQ("r3.a_bits", r3.a_bits, 91u, "%u", unsigned int);
        CHECK_EQ("r3.b_bits", r3.b_bits, -215, "%d", int);
        CHECK_EQ("r3.c_bits", r3.c_bits, 40001u, "%u", unsigned int);
        CHECK_EQ("r3.weight", r3.weight, 256.875, "%.6f", double);
        CHECK_EQ("r3.leaf_x", r3.leaf_x, 909090, "%d", int);
        CHECK_EQ("r3.leaf_y", r3.leaf_y, -808080, "%d", int);
        CHECK_EQ("r3.footer", r3.footer, -9182736455463728LL, "%lld", long long);
    }

    printf("ABI_OK case=34 checks=%d\n", g_abi_checks);
    return 0;
}
