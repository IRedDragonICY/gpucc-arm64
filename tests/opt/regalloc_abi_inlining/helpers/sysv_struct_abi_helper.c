#include "sysv_struct_abi_helper.h"

struct IntDouble16 xtu_transform_id16(struct IntDouble16 in, int scale) {
    struct IntDouble16 out;
    out.tag = in.tag * (int64_t)scale + 7LL;
    out.val = in.val * (double)scale - 0.5;
    return out;
}

struct FloatPairInt16 xtu_transform_fpi16(struct FloatPairInt16 in, float bias) {
    struct FloatPairInt16 out;
    out.f0 = in.f0 + bias;
    out.f1 = in.f1 * 2.0f - bias;
    out.lo = in.lo + in.hi;
    out.hi = in.lo - in.hi;
    return out;
}

struct MemStruct24 xtu_combine_mem24(struct IntDouble16 p, struct MemStruct24 m, struct FloatPairInt16 q) {
    struct MemStruct24 out;
    out.a = p.tag + m.a * 3LL + (int64_t)q.lo;
    out.b = p.val + m.b * 2.0 + (double)(q.f0 + q.f1);
    out.c = m.c + q.hi;
    out.d = m.d * 2 - q.lo;
    return out;
}
