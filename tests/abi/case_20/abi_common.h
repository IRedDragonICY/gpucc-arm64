/* Auto-generated System V AMD64 Cross-ABI test header (seed=4004) */
#ifndef ABI_COMMON_H
#define ABI_COMMON_H
#include <stdint.h>
#include <stddef.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern int g_abi_checks;

typedef struct SSpillInt16_s {
    int64_t a;
    uint64_t b;
} SSpillInt16;

typedef struct SSpillSse16_s {
    double a;
    double b;
} SSpillSse16;

typedef struct SSpillMix16_s {
    int16_t x;
    uint16_t y;
    float z;
    float w;
} SSpillMix16;

int64_t abi_deep_spill_all(int8_t g0, uint8_t g1, int16_t g2, uint16_t g3, int32_t g4, SSpillInt16 si_bound, uint32_t g5_in_r9, int64_t g6_stk, uint64_t g7_stk, _Bool g8_bool_stk, float x0, double x1, float x2, double x3, float x4, double x5, float x6, SSpillSse16 ss_bound, double x7_in_xmm7, float x8_stk, double x9_stk, SSpillMix16 sm_stk, int32_t g9_tail, double x10_tail);
double abi_deep_spill_rand(uint16_t p0, uint16_t p1, uint8_t p2, double p3, SSpillInt16 p4, uint64_t p5, uint8_t p6, int32_t p7, int64_t p8, _Bool p9, uint32_t p10, SSpillMix16 p11, uint16_t p12, uint8_t p13, double p14, uint8_t p15, SSpillSse16 p16, int32_t p17);

#endif /* ABI_COMMON_H */
