// FLAGS: -std=c11
/* Curated System V AMD64 Cross-ABI Case 33 caller: C11 _Alignas(16)/_Alignas(32) */
#include "abi_common.h"

int g_abi_checks = 0;

#define CHECK_EQ(label, expr, exp, fmt, cast_t) do { \
    g_abi_checks++; \
    if ((expr) != (exp)) { \
        fprintf(stderr, "ABI_FAIL case=33 side=caller param=%s expected=" fmt " actual=" fmt "\n", \
                (label), (cast_t)(exp), (cast_t)(expr)); \
        exit(1); \
    } \
} while (0)

int main(void) {
    {
        Align16Small a = { .lanes = { 101, -202, 303, -404 } };
        Align16Small r = abi_align16_reg(-77, a, 12.5);
        CHECK_EQ("reg.lanes[0]", r.lanes[0], 1101, "%d", int);
        CHECK_EQ("reg.lanes[1]", r.lanes[1], -1202, "%d", int);
        CHECK_EQ("reg.lanes[2]", r.lanes[2], 1303, "%d", int);
        CHECK_EQ("reg.lanes[3]", r.lanes[3], -1404, "%d", int);
    }

    {
        Align16Small s16 = { .lanes = { 11, 22, 33, 44 } };
        Align16Field f16 = {
            .tag = -45,
            .pair = { 125.25, -312.5 },
            .seq = 987654,
            .tail = -1234567890123LL
        };
        Align16Field r = abi_align16_sret_spill(
            1001LL, -2002LL, 3003LL, -4004LL, 5005,
            7777777LL,
            s16,
            -88888,
            f16
        );
        if (((uintptr_t)&r % 16u) != 0u) {
            fprintf(stderr, "ABI_FAIL case=33 side=caller param=align16_ret_addr\n");
            exit(1);
        }
        g_abi_checks++;
        CHECK_EQ("f16_ret.tag", r.tag, 63, "%d", int);
        CHECK_EQ("f16_ret.pair[0]", r.pair[0], -64.75, "%.6f", double);
        CHECK_EQ("f16_ret.pair[1]", r.pair[1], 512.125, "%.6f", double);
        CHECK_EQ("f16_ret.seq", r.seq, -456789, "%d", int);
        CHECK_EQ("f16_ret.tail", r.tail, 9876543210987LL, "%lld", long long);
    }

    {
        Align32Block b1 = {
            .hdr = 1234,
            .avx = { 1.5, -2.25, 3.75, -4.125 },
            .q = { 0x1122334455667788LL, -0x0102030405060708LL },
            .crc = 0x55AA1234
        };
        Align32Block b2 = {
            .hdr = -4321,
            .avx = { -10.5, 20.25, -30.75, 40.125 },
            .q = { -99887766554433LL, 44556677889900LL },
            .crc = -135792468
        };
        Align32Block r = abi_align32_sret_spill(
            10LL, 20LL, 30LL, 40LL, 50LL,
            -9191,
            b1,
            8282,
            b2
        );
        if (((uintptr_t)&r % 32u) != 0u) {
            fprintf(stderr, "ABI_FAIL case=33 side=caller param=align32_ret_addr\n");
            exit(1);
        }
        g_abi_checks++;
        CHECK_EQ("b32_ret.hdr", r.hdr, -3087, "%d", int);
        CHECK_EQ("b32_ret.avx[0]", r.avx[0], -9.0, "%.6f", double);
        CHECK_EQ("b32_ret.avx[1]", r.avx[1], 18.0, "%.6f", double);
        CHECK_EQ("b32_ret.avx[2]", r.avx[2], -27.0, "%.6f", double);
        CHECK_EQ("b32_ret.avx[3]", r.avx[3], 36.0, "%.6f", double);
        CHECK_EQ("b32_ret.q[0]", r.q[0], 42424242424242LL, "%lld", long long);
        CHECK_EQ("b32_ret.q[1]", r.q[1], -31313131313131LL, "%lld", long long);
        CHECK_EQ("b32_ret.crc", r.crc, 76543210, "%d", int);
    }

    printf("ABI_OK case=33 checks=%d\n", g_abi_checks);
    return 0;
}
