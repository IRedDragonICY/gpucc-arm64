// FLAGS: -std=c2x
/* Curated System V AMD64 Cross-ABI Case 35: C23 Fixed-Underlying-Type Enums across ABI */
#ifndef ABI_COMMON_H
#define ABI_COMMON_H

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

extern int g_abi_checks;

enum E8 : unsigned char {
    E8_ZERO = 0,
    E8_MID  = 173,
    E8_MAX  = 255
};

enum ES8 : signed char {
    ES8_MIN = -120,
    ES8_NEG = -19,
    ES8_POS = 95
};

enum E16 : short {
    E16_MIN = -31000,
    E16_NEG = -1234,
    E16_POS = 24567
};

enum EU16 : unsigned short {
    EU16_LO  = 1025,
    EU16_MAX = 65500
};

enum E64 : unsigned long long {
    E64_LO = 0x1122334455667788ULL,
    E64_HI = 0xFEDCBA9876543210ULL
};

enum ES64 : long long {
    ES64_NEG = -0x123456789ABCDEF0LL,
    ES64_POS =  0x0FEDCBA987654321LL
};

/* Packed 8-byte struct of narrow fixed-underlying-type enums -> single GP register / RAX return */
typedef struct EnumPack8_s {
    enum E8   a;
    enum ES8  b;
    enum E16  c;
    enum EU16 d;
    enum E8   e;
    enum ES8  f;
} EnumPack8;

/* 16-byte struct mixing fixed enums with float + 64-bit enum -> 2 GP eightbytes (RAX:RDX) */
typedef struct EnumMix16_s {
    enum E8  tag;
    enum E16 code;
    float    ratio;
    enum E64 token64;
} EnumMix16;

static_assert(sizeof(enum E8) == 1 && alignof(enum E8) == 1);
static_assert(sizeof(enum ES8) == 1 && alignof(enum ES8) == 1);
static_assert(sizeof(enum E16) == 2 && alignof(enum E16) == 2);
static_assert(sizeof(enum EU16) == 2 && alignof(enum EU16) == 2);
static_assert(sizeof(enum E64) == 8 && alignof(enum E64) == 8);
static_assert(sizeof(enum ES64) == 8 && alignof(enum ES64) == 8);
static_assert(sizeof(EnumPack8) == 8);
static_assert(sizeof(EnumMix16) == 16);

enum E8   abi_enum_ret_e8(enum E8 x, enum ES8 y);
enum E16  abi_enum_ret_e16(enum E16 x, enum EU16 y);
enum E64  abi_enum_ret_e64(
    enum E8 r0, enum ES8 r1, enum E16 r2, enum EU16 r3, enum E64 r4, enum ES64 r5,
    enum E8 s0, enum ES8 s1, enum E16 s2, enum EU16 s3, enum E64 s4, enum ES64 s5
);
EnumPack8 abi_enum_pack8(EnumPack8 in_pack, enum ES64 salt);
EnumMix16 abi_enum_mix16(EnumMix16 in_mix, EnumPack8 in_pack, double d);

#endif /* ABI_COMMON_H */
