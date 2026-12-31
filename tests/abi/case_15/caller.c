/* Auto-generated ABI caller (seed=3004) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SBf0 arg = (SBf0){ .a = 2047U, .b = (4095), .c = 13799U, .d = -959.00000000 };
      SBf0 inout = arg;
      SBf0 r = abi_bitfield_0(arg, &inout, (int32_t)(902652457), 584.51562500);
    g_abi_checks++;
    if ((inout.a) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_0 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((-4096))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_0 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((-4096)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (26752U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_0 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(26752U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != (60.43750000)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_0 side=caller param=inout_mut.d expected=%.8f actual=%.8f\n", (double)(60.43750000), (double)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (2047U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_0 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(2047U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((0)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (16383U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_0 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(16383U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (186.26562500)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_0 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(186.26562500), (double)(r.d));
        exit(1);
    }
    }
    { SBf1 arg = (SBf1){ .a = 63U, .b = (1), .c = 0U, .d = (3114088), .e = 536870911U, .x = -585.53125000, .y = (int64_t)(18896277485442605LL) };
      SBf1 inout = arg;
      SBf1 r = abi_bitfield_1(arg, &inout, (int32_t)(396300069), -4.53125000);
    g_abi_checks++;
    if ((inout.a) != (94U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(94U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((-1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=inout_mut.d expected=%d actual=%d\n", (int)((-1)), (int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.e) != (536870911U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=inout_mut.e expected=%u actual=%u\n", (unsigned int)(536870911U), (unsigned int)(inout.e));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.x) != (-852.29687500)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=inout_mut.x expected=%.8f actual=%.8f\n", (double)(-852.29687500), (double)(inout.x));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.y) != ((int64_t)(-255544034398042500LL))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=inout_mut.y expected=%lld actual=%lld\n", (long long)((int64_t)(-255544034398042500LL)), (long long)(inout.y));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (108U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(108U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((-167))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=ret.b expected=%d actual=%d\n", (int)((-167)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (4095U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(4095U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((-16777216))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=ret.d expected=%d actual=%d\n", (int)((-16777216)), (int)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != (29060898U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=ret.e expected=%u actual=%u\n", (unsigned int)(29060898U), (unsigned int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.x) != (-825.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=ret.x expected=%.8f actual=%.8f\n", (double)(-825.18750000), (double)(r.x));
        exit(1);
    }
    g_abi_checks++;
    if ((r.y) != ((int64_t)(28919138991516176LL))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_1 side=caller param=ret.y expected=%lld actual=%lld\n", (long long)((int64_t)(28919138991516176LL)), (long long)(r.y));
        exit(1);
    }
    }
    { SBf2 arg = (SBf2){ .a = 31U, .b = (-16), .c = (-4096), .d = 524287U, .tail = (int16_t)(-162) };
      SBf2 inout = arg;
      SBf2 r = abi_bitfield_2(arg, &inout, (int32_t)(309160877), 133.34375000);
    g_abi_checks++;
    if ((inout.a) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_2 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_2 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((0)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_2 side=caller param=inout_mut.c expected=%d actual=%d\n", (int)((1)), (int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != (524287U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_2 side=caller param=inout_mut.d expected=%u actual=%u\n", (unsigned int)(524287U), (unsigned int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.tail) != ((int16_t)(-21459))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_2 side=caller param=inout_mut.tail expected=%d actual=%d\n", (int)((int16_t)(-21459)), (int)(inout.tail));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (48U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_2 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(48U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_2 side=caller param=ret.b expected=%d actual=%d\n", (int)((0)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((1505))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_2 side=caller param=ret.c expected=%d actual=%d\n", (int)((1505)), (int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (524287U)) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_2 side=caller param=ret.d expected=%u actual=%u\n", (unsigned int)(524287U), (unsigned int)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.tail) != ((int16_t)(-9148))) {
        fprintf(stderr, "ABI_FAIL seed=3004 func=abi_bitfield_2 side=caller param=ret.tail expected=%d actual=%d\n", (int)((int16_t)(-9148)), (int)(r.tail));
        exit(1);
    }
    }
    printf("ABI_OK seed=3004 checks=%d\n", g_abi_checks);
    return 0;
}
