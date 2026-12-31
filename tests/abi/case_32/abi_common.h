/* Auto-generated System V AMD64 Cross-ABI test header (seed=7003) */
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
    int32_t a;
    int32_t b;
    int16_t c;
    int8_t d;
} SInt;

typedef struct SSse_s {
    double a;
    float b;
} SSse;

typedef struct SMixA_s {
    int32_t i;
    float f;
    double d;
} SMixA;

typedef struct SMixB_s {
    int16_t x;
    uint16_t y;
    float z;
    float w;
} SMixB;

SInt abi_small_0(int32_t p_i0, SInt p_s0, double p_d0, SSse p_s1, float p_f0, SMixA p_s2, int64_t p_q0, SMixB p_s3);
SSse abi_small_1(int32_t p_i0, SSse p_s0, double p_d0, SMixA p_s1, float p_f0, SMixB p_s2, int64_t p_q0, SInt p_s3);
SMixA abi_small_2(int32_t p_i0, SMixA p_s0, double p_d0, SMixB p_s1, float p_f0, SInt p_s2, int64_t p_q0, SSse p_s3);
SMixB abi_small_3(int32_t p_i0, SMixB p_s0, double p_d0, SInt p_s1, float p_f0, SSse p_s2, int64_t p_q0, SMixA p_s3);
typedef struct SLargeA_s {
    uint64_t a;
    uint64_t b;
    uint8_t c;
} SLargeA;

typedef struct SLargeB_s {
    int64_t a;
    double b;
    int64_t c;
    double d;
    uint32_t e;
    float f;
    int64_t g;
    uint64_t h;
} SLargeB;

SLargeA abi_large_0(int64_t g1, int32_t g2, SLargeB big1, uint16_t g3, double x1, int8_t g4, uint64_t g5, int32_t g6, float x2, int64_t g7, SLargeA big2, double x3);
SLargeB abi_large_1(int64_t g1, int32_t g2, SLargeA big1, uint16_t g3, double x1, int8_t g4, uint64_t g5, int32_t g6, float x2, int64_t g7, SLargeB big2, double x3);
typedef struct SBf0_s {
    unsigned int a : 6;
    signed int b : 5;
    unsigned int : 0;
    signed int c : 13;
    unsigned int d : 19;
    int16_t tail;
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
    unsigned int a : 11;
    signed int b : 13;
    unsigned int c : 15;
    double d;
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
    int32_t i;
    float f;
    double d;
} SSpillMix16;

int64_t abi_deep_spill_all(int8_t g0, uint8_t g1, int16_t g2, uint16_t g3, int32_t g4, SSpillInt16 si_bound, uint32_t g5_in_r9, int64_t g6_stk, uint64_t g7_stk, _Bool g8_bool_stk, float x0, double x1, float x2, double x3, float x4, double x5, float x6, SSpillSse16 ss_bound, double x7_in_xmm7, float x8_stk, double x9_stk, SSpillMix16 sm_stk, int32_t g9_tail, double x10_tail);
double abi_deep_spill_rand(float p0, float p1, int8_t p2, float p3, SSpillInt16 p4, int64_t p5, int32_t p6, int64_t p7, int64_t p8, uint16_t p9, int32_t p10, SSpillSse16 p11, uint16_t p12, uint8_t p13, uint16_t p14, double p15, SSpillInt16 p16, double p17);
int64_t abi_variadic_mix(const char *fmt, int32_t f_tag, double f_d0, int64_t f_q0, double f_d1, ...);
typedef struct SCbMix_s {
    float a;
    int32_t i;
    float b;
    float c;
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
