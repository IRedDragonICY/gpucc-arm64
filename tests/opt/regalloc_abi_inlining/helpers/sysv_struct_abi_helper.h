#ifndef SYSV_STRUCT_ABI_HELPER_H
#define SYSV_STRUCT_ABI_HELPER_H

#include <stdint.h>

// 16B: (INTEGER, SSE) eightbytes -> RDI + XMM0 on entry, RAX + XMM0 on return!
struct IntDouble16 {
    int64_t tag;
    double  val;
};

// 16B: (SSE, INTEGER) eightbytes -> XMM0 + RDI on entry, XMM0 + RAX on return!
struct FloatPairInt16 {
    float   f0;
    float   f1;
    int32_t lo;
    int32_t hi;
};

// 24B: > 16B -> MEMORY class (passed on stack, returned via hidden sret pointer in RDI!)
struct MemStruct24 {
    int64_t a;
    double  b;
    int32_t c;
    int32_t d;
};

struct IntDouble16 xtu_transform_id16(struct IntDouble16 in, int scale);
struct FloatPairInt16 xtu_transform_fpi16(struct FloatPairInt16 in, float bias);
struct MemStruct24 xtu_combine_mem24(struct IntDouble16 p, struct MemStruct24 m, struct FloatPairInt16 q);

#endif
