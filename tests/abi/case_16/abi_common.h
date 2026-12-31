/* Auto-generated System V AMD64 Cross-ABI test header (seed=3005) */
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
    unsigned int a : 6;
    signed int b : 5;
    unsigned int : 0;
    signed int c : 13;
    unsigned int d : 19;
    int16_t tail;
} SBf1;

SBf1 abi_bitfield_1(SBf1 byval, SBf1 *byptr, int32_t tag, double dx);
typedef struct SBf2_s {
    unsigned int flag : 1;
    signed int s1 : 1;
    unsigned int u31 : 31;
    signed int s31 : 31;
    unsigned int u17 : 17;
} SBf2;

SBf2 abi_bitfield_2(SBf2 byval, SBf2 *byptr, int32_t tag, double dx);

#endif /* ABI_COMMON_H */
