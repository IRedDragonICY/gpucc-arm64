/* Auto-generated System V AMD64 Cross-ABI test header (seed=1004) */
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
    int16_t b;
    uint8_t c;
    _Bool d;
} SInt;

typedef struct SSse_s {
    float a;
} SSse;

typedef struct SMixA_s {
    int16_t x;
    uint16_t y;
    float z;
    float w;
} SMixA;

typedef struct SMixB_s {
    float a;
    float b;
    int64_t q;
} SMixB;

SInt abi_small_0(int32_t p_i0, SInt p_s0, double p_d0, SSse p_s1, float p_f0, SMixA p_s2, int64_t p_q0, SMixB p_s3);
SSse abi_small_1(int32_t p_i0, SSse p_s0, double p_d0, SMixA p_s1, float p_f0, SMixB p_s2, int64_t p_q0, SInt p_s3);
SMixA abi_small_2(int32_t p_i0, SMixA p_s0, double p_d0, SMixB p_s1, float p_f0, SInt p_s2, int64_t p_q0, SSse p_s3);
SMixB abi_small_3(int32_t p_i0, SMixB p_s0, double p_d0, SInt p_s1, float p_f0, SSse p_s2, int64_t p_q0, SMixA p_s3);

#endif /* ABI_COMMON_H */
