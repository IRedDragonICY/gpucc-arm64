/* Auto-generated System V AMD64 Cross-ABI test header (seed=2003) */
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

typedef struct SLargeA_s {
    float a;
    float b;
    float c;
    float d;
    float e;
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

#endif /* ABI_COMMON_H */
