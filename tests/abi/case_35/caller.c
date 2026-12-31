// FLAGS: -std=c2x
/* Curated System V AMD64 Cross-ABI Case 35 caller: C23 Fixed-Underlying-Type Enums */
#include "abi_common.h"

int g_abi_checks = 0;

#define CHECK_EQ(label, expr, exp, fmt, cast_t) do { \
    g_abi_checks++; \
    if ((expr) != (exp)) { \
        fprintf(stderr, "ABI_FAIL case=35 side=caller param=%s expected=" fmt " actual=" fmt "\n", \
                (label), (cast_t)(exp), (cast_t)(expr)); \
        exit(1); \
    } \
} while (0)

int main(void) {
    {
        enum E8 r8 = abi_enum_ret_e8(E8_MAX, ES8_MIN);
        CHECK_EQ("ret_e8", r8, E8_MID, "%u", unsigned int);

        enum E16 r16 = abi_enum_ret_e16(E16_MIN, EU16_MAX);
        CHECK_EQ("ret_e16", r16, E16_NEG, "%d", int);
    }

    {
        enum E64 r64 = abi_enum_ret_e64(
            E8_MID, ES8_NEG, E16_MIN, EU16_MAX, E64_HI, ES64_NEG,
            E8_MAX, ES8_MIN, E16_POS, EU16_LO,  E64_LO, ES64_POS
        );
        CHECK_EQ("ret_e64", r64, E64_HI, "%llu", unsigned long long);
    }

    {
        EnumPack8 p = {
            .a = E8_MAX,
            .b = ES8_MIN,
            .c = E16_NEG,
            .d = EU16_MAX,
            .e = E8_MID,
            .f = ES8_POS
        };
        EnumPack8 rp = abi_enum_pack8(p, ES64_NEG);
        CHECK_EQ("rp.a", rp.a, E8_MID, "%u", unsigned int);
        CHECK_EQ("rp.b", rp.b, ES8_NEG, "%d", int);
        CHECK_EQ("rp.c", rp.c, E16_POS, "%d", int);
        CHECK_EQ("rp.d", rp.d, EU16_LO, "%u", unsigned int);
        CHECK_EQ("rp.e", rp.e, E8_ZERO, "%u", unsigned int);
        CHECK_EQ("rp.f", rp.f, ES8_MIN, "%d", int);

        EnumMix16 m = {
            .tag = E8_MID,
            .code = E16_MIN,
            .ratio = -37.25f,
            .token64 = E64_LO
        };
        EnumMix16 rm = abi_enum_mix16(m, p, 128.5);
        CHECK_EQ("rm.tag", rm.tag, E8_MAX, "%u", unsigned int);
        CHECK_EQ("rm.code", rm.code, E16_POS, "%d", int);
        CHECK_EQ("rm.ratio", rm.ratio, 91.75f, "%.6f", double);
        CHECK_EQ("rm.token64", rm.token64, E64_HI, "%llu", unsigned long long);
    }

    printf("ABI_OK case=35 checks=%d\n", g_abi_checks);
    return 0;
}
