/* Auto-generated System V AMD64 Cross-ABI test header (seed=7002) */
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

typedef struct SInt_s {
    int8_t a;
    int32_t b;
    int16_t c;
    int64_t d;
} SInt;

typedef struct SSse_s {
    float a;
    float b;
    float c;
    float d;
} SSse;

typedef struct SMixA_s {
    float a;
    float b;
    int64_t q;
} SMixA;

typedef struct SMixB_s {
    uint8_t b;
    float f;
    double d;
} SMixB;

SInt abi_small_0(int32_t p_i0, SInt p_s0, double p_d0, SSse p_s1, float p_f0, SMixA p_s2, int64_t p_q0, SMixB p_s3);
SSse abi_small_1(int32_t p_i0, SSse p_s0, double p_d0, SMixA p_s1, float p_f0, SMixB p_s2, int64_t p_q0, SInt p_s3);
SMixA abi_small_2(int32_t p_i0, SMixA p_s0, double p_d0, SMixB p_s1, float p_f0, SInt p_s2, int64_t p_q0, SSse p_s3);
SMixB abi_small_3(int32_t p_i0, SMixB p_s0, double p_d0, SInt p_s1, float p_f0, SSse p_s2, int64_t p_q0, SMixA p_s3);
typedef struct SLargeA_s {
    int64_t a;
    double b;
    int32_t c;
    float d;
} SLargeA;

typedef struct SLargeB_s {
    int64_t a;
    double b;
    uint32_t c;
    float d;
    int16_t e;
    int64_t f;
} SLargeB;

SLargeA abi_large_0(int64_t g1, int32_t g2, SLargeB big1, uint16_t g3, double x1, int8_t g4, uint64_t g5, int32_t g6, float x2, int64_t g7, SLargeA big2, double x3);
SLargeB abi_large_1(int64_t g1, int32_t g2, SLargeA big1, uint16_t g3, double x1, int8_t g4, uint64_t g5, int32_t g6, float x2, int64_t g7, SLargeB big2, double x3);
typedef struct SBf0_s {
    unsigned int a : 7;
    signed int b : 10;
    unsigned int c : 12;
    unsigned int : 0;
    signed int d : 25;
    unsigned int e : 29;
    double x;
    int64_t y;
} SBf0;

SBf0 abi_bitfield_0(SBf0 byval, SBf0 *byptr, int32_t tag, double dx);
typedef struct SBf1_s {
    unsigned int a : 5;
    signed int b : 7;
    unsigned int c : 9;
    signed int d : 11;
} SBf1;

SBf1 abi_bitfield_1(SBf1 byval, SBf1 *byptr, int32_t tag, double dx);
typedef struct SBf2_s {
    unsigned int a : 6;
    signed int b : 5;
    unsigned int : 0;
    signed int c : 13;
    unsigned int d : 19;
    int16_t tail;
} SBf2;

SBf2 abi_bitfield_2(SBf2 byval, SBf2 *byptr, int32_t tag, double dx);
typedef struct SSpillInt16_s {
    int64_t a;
    uint64_t b;
} SSpillInt16;

typedef struct SSpillSse16_s {
    double a;
    double b;
} SSpillSse16;

typedef struct SSpillMix16_s {
    double d;
    int32_t i;
    float f;
} SSpillMix16;

int64_t abi_deep_spill_all(int8_t g0, uint8_t g1, int16_t g2, uint16_t g3, int32_t g4, SSpillInt16 si_bound, uint32_t g5_in_r9, int64_t g6_stk, uint64_t g7_stk, _Bool g8_bool_stk, float x0, double x1, float x2, double x3, float x4, double x5, float x6, SSpillSse16 ss_bound, double x7_in_xmm7, float x8_stk, double x9_stk, SSpillMix16 sm_stk, int32_t g9_tail, double x10_tail);
double abi_deep_spill_rand(int64_t p0, float p1, _Bool p2, int32_t p3, SSpillSse16 p4, uint32_t p5, int16_t p6, uint16_t p7, uint32_t p8, int32_t p9, _Bool p10, SSpillMix16 p11, _Bool p12, uint64_t p13, uint32_t p14, float p15, SSpillMix16 p16, uint8_t p17);
int64_t abi_variadic_mix(const char *fmt, int32_t f_tag, double f_d0, int64_t f_q0, double f_d1, ...);
typedef struct SCbMix_s {
    uint8_t b;
    float f;
    double d;
} SCbMix;

typedef struct SCbLarge_s {
    int64_t a;
    double b;
    uint32_t c;
    float d;
    int16_t e;
    int64_t f;
} SCbLarge;

typedef SCbMix (*cb_small_fn)(int32_t a, SCbMix m, double d, SCbLarge l, float f);
typedef SCbLarge (*cb_large_fn)(SCbLarge l, int64_t k, SCbMix m, double d);
SCbMix abi_callback_dispatch(cb_small_fn cb1, cb_large_fn cb2, int32_t token, double scale);

#endif /* ABI_COMMON_H */
