// FLAGS: -std=c2x
/* Curated System V AMD64 Cross-ABI Case 35 callee: C23 Fixed-Underlying-Type Enums */
#include "abi_common.h"

#define CHECK_EQ(label, expr, exp, fmt, cast_t) do { \
    g_abi_checks++; \
    if ((expr) != (exp)) { \
        fprintf(stderr, "ABI_FAIL case=35 side=callee param=%s expected=" fmt " actual=" fmt "\n", \
                (label), (cast_t)(exp), (cast_t)(expr)); \
        exit(1); \
    } \
} while (0)

enum E8 abi_enum_ret_e8(enum E8 x, enum ES8 y) {
    CHECK_EQ("x", x, E8_MAX, "%u", unsigned int);
    CHECK_EQ("y", y, ES8_MIN, "%d", int);
    CHECK_EQ("y_lt_zero", (y < 0), 1, "%d", int);
    return E8_MID;
}

enum E16 abi_enum_ret_e16(enum E16 x, enum EU16 y) {
    CHECK_EQ("x", x, E16_MIN, "%d", int);
    CHECK_EQ("y", y, EU16_MAX, "%u", unsigned int);
    return E16_NEG;
}

enum E64 abi_enum_ret_e64(
    enum E8 r0, enum ES8 r1, enum E16 r2, enum EU16 r3, enum E64 r4, enum ES64 r5,
    enum E8 s0, enum ES8 s1, enum E16 s2, enum EU16 s3, enum E64 s4, enum ES64 s5
) {
    CHECK_EQ("r0", r0, E8_MID, "%u", unsigned int);
    CHECK_EQ("r1", r1, ES8_NEG, "%d", int);
    CHECK_EQ("r2", r2, E16_MIN, "%d", int);
    CHECK_EQ("r3", r3, EU16_MAX, "%u", unsigned int);
    CHECK_EQ("r4", r4, E64_HI, "%llu", unsigned long long);
    CHECK_EQ("r5", r5, ES64_NEG, "%lld", long long);
    CHECK_EQ("s0", s0, E8_MAX, "%u", unsigned int);
    CHECK_EQ("s1", s1, ES8_MIN, "%d", int);
    CHECK_EQ("s2", s2, E16_POS, "%d", int);
    CHECK_EQ("s3", s3, EU16_LO, "%u", unsigned int);
    CHECK_EQ("s4", s4, E64_LO, "%llu", unsigned long long);
    CHECK_EQ("s5", s5, ES64_POS, "%lld", long long);
    return E64_HI;
}

EnumPack8 abi_enum_pack8(EnumPack8 in_pack, enum ES64 salt) {
    CHECK_EQ("in_pack.a", in_pack.a, E8_MAX, "%u", unsigned int);
    CHECK_EQ("in_pack.b", in_pack.b, ES8_MIN, "%d", int);
    CHECK_EQ("in_pack.c", in_pack.c, E16_NEG, "%d", int);
    CHECK_EQ("in_pack.d", in_pack.d, EU16_MAX, "%u", unsigned int);
    CHECK_EQ("in_pack.e", in_pack.e, E8_MID, "%u", unsigned int);
    CHECK_EQ("in_pack.f", in_pack.f, ES8_POS, "%d", int);
    CHECK_EQ("salt", salt, ES64_NEG, "%lld", long long);
    return (EnumPack8){
        .a = E8_MID,
        .b = ES8_NEG,
        .c = E16_POS,
        .d = EU16_LO,
        .e = E8_ZERO,
        .f = ES8_MIN
    };
}

EnumMix16 abi_enum_mix16(EnumMix16 in_mix, EnumPack8 in_pack, double d) {
    CHECK_EQ("in_mix.tag", in_mix.tag, E8_MID, "%u", unsigned int);
    CHECK_EQ("in_mix.code", in_mix.code, E16_MIN, "%d", int);
    CHECK_EQ("in_mix.ratio", in_mix.ratio, -37.25f, "%.6f", double);
    CHECK_EQ("in_mix.token64", in_mix.token64, E64_LO, "%llu", unsigned long long);
    CHECK_EQ("in_pack.a", in_pack.a, E8_MAX, "%u", unsigned int);
    CHECK_EQ("in_pack.f", in_pack.f, ES8_POS, "%d", int);
    CHECK_EQ("d", d, 128.5, "%.6f", double);
    return (EnumMix16){
        .tag = E8_MAX,
        .code = E16_POS,
        .ratio = 91.75f,
        .token64 = E64_HI
    };
}
