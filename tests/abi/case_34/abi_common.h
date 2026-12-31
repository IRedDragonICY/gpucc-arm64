// FLAGS: -std=c11
/* Curated System V AMD64 Cross-ABI Case 34: C11 Nested Anonymous Structs/Unions + Bitfields */
#ifndef ABI_COMMON_H
#define ABI_COMMON_H

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

extern int g_abi_checks;

/* 16B struct: EB0 = INTEGER (nested anon struct/union + bitfields), EB1 = SSE (anon union double/2xfloat) */
typedef struct AnonIntSse16_s {
    struct {
        int16_t tag;
        union {
            struct {
                uint16_t bf_lo : 5;
                int16_t  bf_hi : 11;
            };
            uint16_t raw_bf;
        };
        int32_t seq;
    };
    union {
        double d_metric;
        struct {
            float f_lo;
            float f_hi;
        };
    };
} AnonIntSse16;

/* 16B struct: EB0 = SSE (anon struct of 2 floats), EB1 = INTEGER (nested anon union/struct + bitfields) */
typedef struct AnonSseInt16_s {
    struct {
        float fx;
        float fy;
    };
    struct {
        unsigned int mode : 3;
        signed int   delta : 13;
        unsigned int flags : 16;
        union {
            int32_t id_i32;
            uint32_t id_u32;
        };
    };
} AnonSseInt16;

/* 32B struct (MEMORY class, hidden sret): 3-level nested anonymous structs/unions + bitfields + double */
typedef struct AnonLarge32_s {
    int32_t magic;
    struct {
        unsigned int a_bits : 7;
        signed int   b_bits : 9;
        unsigned int c_bits : 16;
    };
    union {
        struct {
            double weight;
            struct {
                int32_t leaf_x;
                int32_t leaf_y;
            };
        };
        struct {
            int64_t alt_q0;
            int64_t alt_q1;
        };
    };
    int64_t footer;
} AnonLarge32;

_Static_assert(sizeof(AnonIntSse16) == 16, "AnonIntSse16 must be 16B (INT+SSE)");
_Static_assert(sizeof(AnonSseInt16) == 16, "AnonSseInt16 must be 16B (SSE+INT)");
_Static_assert(sizeof(AnonLarge32) == 32, "AnonLarge32 must be 32B (MEMORY)");

AnonIntSse16 abi_anon_int_sse(AnonIntSse16 a, AnonSseInt16 b, double scale, int32_t bias);
AnonSseInt16 abi_anon_sse_int(int32_t k0, AnonSseInt16 s, AnonIntSse16 m, AnonSseInt16 *inout);
AnonLarge32  abi_anon_large_mem(AnonIntSse16 reg_a, AnonLarge32 byval, AnonLarge32 *byptr, AnonSseInt16 reg_b);

#endif /* ABI_COMMON_H */
