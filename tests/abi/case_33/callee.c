// FLAGS: -std=c11
/* Curated System V AMD64 Cross-ABI Case 33 callee: C11 _Alignas(16)/_Alignas(32) */
#include "abi_common.h"

#define CHECK_EQ(label, expr, exp, fmt, cast_t) do { \
    g_abi_checks++; \
    if ((expr) != (exp)) { \
        fprintf(stderr, "ABI_FAIL case=33 side=callee param=%s expected=" fmt " actual=" fmt "\n", \
                (label), (cast_t)(exp), (cast_t)(expr)); \
        exit(1); \
    } \
} while (0)

Align16Small abi_align16_reg(int32_t lead, Align16Small in_reg, double scale) {
    if (((uintptr_t)&in_reg % 16u) != 0u) {
        fprintf(stderr, "ABI_FAIL case=33 side=callee param=in_reg_align16\n");
        exit(1);
    }
    g_abi_checks++;
    CHECK_EQ("lead", lead, -77, "%d", int);
    CHECK_EQ("scale", scale, 12.5, "%.6f", double);
    CHECK_EQ("in_reg.lanes[0]", in_reg.lanes[0], 101, "%d", int);
    CHECK_EQ("in_reg.lanes[1]", in_reg.lanes[1], -202, "%d", int);
    CHECK_EQ("in_reg.lanes[2]", in_reg.lanes[2], 303, "%d", int);
    CHECK_EQ("in_reg.lanes[3]", in_reg.lanes[3], -404, "%d", int);
    return (Align16Small){ .lanes = { 1101, -1202, 1303, -1404 } };
}

Align16Field abi_align16_sret_spill(
    int64_t g1, int64_t g2, int64_t g3, int64_t g4, int32_t g5,
    int64_t stk_odd,
    Align16Small s16_stk,
    int32_t stk_odd2,
    Align16Field f16_stk
) {
    if (((uintptr_t)&s16_stk % 16u) != 0u || ((uintptr_t)&f16_stk % 16u) != 0u) {
        fprintf(stderr, "ABI_FAIL case=33 side=callee param=spill_align16\n");
        exit(1);
    }
    g_abi_checks += 2;
    CHECK_EQ("g1", g1, 1001LL, "%lld", long long);
    CHECK_EQ("g2", g2, -2002LL, "%lld", long long);
    CHECK_EQ("g3", g3, 3003LL, "%lld", long long);
    CHECK_EQ("g4", g4, -4004LL, "%lld", long long);
    CHECK_EQ("g5", g5, 5005, "%d", int);
    CHECK_EQ("stk_odd", stk_odd, 7777777LL, "%lld", long long);
    CHECK_EQ("s16_stk.lanes[0]", s16_stk.lanes[0], 11, "%d", int);
    CHECK_EQ("s16_stk.lanes[1]", s16_stk.lanes[1], 22, "%d", int);
    CHECK_EQ("s16_stk.lanes[2]", s16_stk.lanes[2], 33, "%d", int);
    CHECK_EQ("s16_stk.lanes[3]", s16_stk.lanes[3], 44, "%d", int);
    CHECK_EQ("stk_odd2", stk_odd2, -88888, "%d", int);
    CHECK_EQ("f16_stk.tag", f16_stk.tag, -45, "%d", int);
    CHECK_EQ("f16_stk.pair[0]", f16_stk.pair[0], 125.25, "%.6f", double);
    CHECK_EQ("f16_stk.pair[1]", f16_stk.pair[1], -312.5, "%.6f", double);
    CHECK_EQ("f16_stk.seq", f16_stk.seq, 987654, "%d", int);
    CHECK_EQ("f16_stk.tail", f16_stk.tail, -1234567890123LL, "%lld", long long);
    return (Align16Field){
        .tag = 63,
        .pair = { -64.75, 512.125 },
        .seq = -456789,
        .tail = 9876543210987LL
    };
}

Align32Block abi_align32_sret_spill(
    int64_t g1, int64_t g2, int64_t g3, int64_t g4, int64_t g5,
    int32_t stk_pad1,
    Align32Block b32_first,
    int32_t stk_pad2,
    Align32Block b32_second
) {
    if (((uintptr_t)&b32_first % 32u) != 0u || ((uintptr_t)&b32_second % 32u) != 0u) {
        fprintf(stderr, "ABI_FAIL case=33 side=callee param=spill_align32\n");
        exit(1);
    }
    g_abi_checks += 2;
    CHECK_EQ("g1", g1, 10LL, "%lld", long long);
    CHECK_EQ("g2", g2, 20LL, "%lld", long long);
    CHECK_EQ("g3", g3, 30LL, "%lld", long long);
    CHECK_EQ("g4", g4, 40LL, "%lld", long long);
    CHECK_EQ("g5", g5, 50LL, "%lld", long long);
    CHECK_EQ("stk_pad1", stk_pad1, -9191, "%d", int);
    CHECK_EQ("b32_first.hdr", b32_first.hdr, 1234, "%d", int);
    CHECK_EQ("b32_first.avx[0]", b32_first.avx[0], 1.5, "%.6f", double);
    CHECK_EQ("b32_first.avx[1]", b32_first.avx[1], -2.25, "%.6f", double);
    CHECK_EQ("b32_first.avx[2]", b32_first.avx[2], 3.75, "%.6f", double);
    CHECK_EQ("b32_first.avx[3]", b32_first.avx[3], -4.125, "%.6f", double);
    CHECK_EQ("b32_first.q[0]", b32_first.q[0], 0x1122334455667788LL, "%lld", long long);
    CHECK_EQ("b32_first.q[1]", b32_first.q[1], -0x0102030405060708LL, "%lld", long long);
    CHECK_EQ("b32_first.crc", b32_first.crc, 0x55AA1234, "%d", int);
    CHECK_EQ("stk_pad2", stk_pad2, 8282, "%d", int);
    CHECK_EQ("b32_second.hdr", b32_second.hdr, -4321, "%d", int);
    CHECK_EQ("b32_second.avx[0]", b32_second.avx[0], -10.5, "%.6f", double);
    CHECK_EQ("b32_second.avx[1]", b32_second.avx[1], 20.25, "%.6f", double);
    CHECK_EQ("b32_second.avx[2]", b32_second.avx[2], -30.75, "%.6f", double);
    CHECK_EQ("b32_second.avx[3]", b32_second.avx[3], 40.125, "%.6f", double);
    CHECK_EQ("b32_second.q[0]", b32_second.q[0], -99887766554433LL, "%lld", long long);
    CHECK_EQ("b32_second.q[1]", b32_second.q[1], 44556677889900LL, "%lld", long long);
    CHECK_EQ("b32_second.crc", b32_second.crc, -135792468, "%d", int);

    return (Align32Block){
        .hdr = (int16_t)(b32_first.hdr + b32_second.hdr),
        .avx = {
            b32_first.avx[0] + b32_second.avx[0],
            b32_first.avx[1] + b32_second.avx[1],
            b32_first.avx[2] + b32_second.avx[2],
            b32_first.avx[3] + b32_second.avx[3]
        },
        .q = { 42424242424242LL, -31313131313131LL },
        .crc = 76543210
    };
}
