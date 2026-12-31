// FLAGS: -std=c11
/* Curated System V AMD64 Cross-ABI Case 33: C11 _Alignas(16) & _Alignas(32) structs and fields */
#ifndef ABI_COMMON_H
#define ABI_COMMON_H

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

extern int g_abi_checks;

/* 16-byte struct with 16-byte alignment: fits in 2 GP regs or spills to 16B-aligned stack slot */
typedef struct Align16Small_s {
    _Alignas(16) int32_t lanes[4];
} Align16Small;

/* 48-byte struct with _Alignas(16) interior member (MEMORY class, hidden sret in RDI) */
typedef struct Align16Field_s {
    int8_t tag;
    _Alignas(16) double pair[2];
    int32_t seq;
    int64_t tail;
} Align16Field;

/* 96-byte struct with _Alignas(32) interior members (MEMORY class, 32B stack parameter alignment!) */
typedef struct Align32Block_s {
    int16_t hdr;
    _Alignas(32) double avx[4];
    _Alignas(32) int64_t q[2];
    int32_t crc;
} Align32Block;

_Static_assert(_Alignof(Align16Small) == 16 && sizeof(Align16Small) == 16, "Align16Small layout");
_Static_assert(_Alignof(Align16Field) == 16 && sizeof(Align16Field) == 48, "Align16Field layout");
_Static_assert(offsetof(Align16Field, pair) == 16 && offsetof(Align16Field, seq) == 32, "Align16Field offsets");
_Static_assert(_Alignof(Align32Block) == 32 && sizeof(Align32Block) == 96, "Align32Block layout");
_Static_assert(offsetof(Align32Block, avx) == 32 && offsetof(Align32Block, q) == 64, "Align32Block offsets");

Align16Small abi_align16_reg(int32_t lead, Align16Small in_reg, double scale);

Align16Field abi_align16_sret_spill(
    int64_t g1, int64_t g2, int64_t g3, int64_t g4, int32_t g5,
    int64_t stk_odd,
    Align16Small s16_stk,
    int32_t stk_odd2,
    Align16Field f16_stk
);

Align32Block abi_align32_sret_spill(
    int64_t g1, int64_t g2, int64_t g3, int64_t g4, int64_t g5,
    int32_t stk_pad1,
    Align32Block b32_first,
    int32_t stk_pad2,
    Align32Block b32_second
);

#endif /* ABI_COMMON_H */
