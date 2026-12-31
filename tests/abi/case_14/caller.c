/* Auto-generated ABI caller (seed=3003) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SBf0 arg = (SBf0){ .flag = 0U, .s1 = (0), .u31 = 0U, .s31 = (0), .u17 = 1U };
      SBf0 inout = arg;
      SBf0 r = abi_bitfield_0(arg, &inout, (int32_t)(371143751), -715.15625000);
    g_abi_checks++;
    if ((inout.flag) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=caller param=inout_mut.flag expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.flag));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.s1) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=caller param=inout_mut.s1 expected=%d actual=%d\n", (int)((0)), (int)(inout.s1));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.u31) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=caller param=inout_mut.u31 expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.u31));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.s31) != ((1073741823))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=caller param=inout_mut.s31 expected=%d actual=%d\n", (int)((1073741823)), (int)(inout.s31));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.u17) != (131071U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=caller param=inout_mut.u17 expected=%u actual=%u\n", (unsigned int)(131071U), (unsigned int)(inout.u17));
        exit(1);
    }
    g_abi_checks++;
    if ((r.flag) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=caller param=ret.flag expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(r.flag));
        exit(1);
    }
    g_abi_checks++;
    if ((r.s1) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=caller param=ret.s1 expected=%d actual=%d\n", (int)((-1)), (int)(r.s1));
        exit(1);
    }
    g_abi_checks++;
    if ((r.u31) != (1073741823U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=caller param=ret.u31 expected=%u actual=%u\n", (unsigned int)(1073741823U), (unsigned int)(r.u31));
        exit(1);
    }
    g_abi_checks++;
    if ((r.s31) != ((-403402387))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=caller param=ret.s31 expected=%d actual=%d\n", (int)((-403402387)), (int)(r.s31));
        exit(1);
    }
    g_abi_checks++;
    if ((r.u17) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=caller param=ret.u17 expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(r.u17));
        exit(1);
    }
    }
    { SBf1 arg = (SBf1){ .a = 23U, .b = (0), .c = 255U, .d = (-1024) };
      SBf1 inout = arg;
      SBf1 r = abi_bitfield_1(arg, &inout, (int32_t)(845516783), 788.37500000);
    g_abi_checks++;
    if ((inout.a) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != ((1023))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=caller param=inout_mut.d expected=%d actual=%d\n", (int)((1023)), (int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=caller param=ret.b expected=%d actual=%d\n", (int)((1)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=caller param=ret.d expected=%d actual=%d\n", (int)((1)), (int)(r.d));
        exit(1);
    }
    }
    { SBf2 arg = (SBf2){ .a = 1U, .b = (1), .c = (1), .d = 0U, .tail = (int16_t)(17439) };
      SBf2 inout = arg;
      SBf2 r = abi_bitfield_2(arg, &inout, (int32_t)(-95240258), -812.12500000);
    g_abi_checks++;
    if ((inout.a) != (63U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(63U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != ((4095))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=caller param=inout_mut.c expected=%d actual=%d\n", (int)((4095)), (int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != (524287U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=caller param=inout_mut.d expected=%u actual=%u\n", (unsigned int)(524287U), (unsigned int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.tail) != ((int16_t)(18045))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=caller param=inout_mut.tail expected=%d actual=%d\n", (int)((int16_t)(18045)), (int)(inout.tail));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=caller param=ret.b expected=%d actual=%d\n", (int)((0)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((-4096))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=caller param=ret.c expected=%d actual=%d\n", (int)((-4096)), (int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (262143U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=caller param=ret.d expected=%u actual=%u\n", (unsigned int)(262143U), (unsigned int)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.tail) != ((int16_t)(769))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=caller param=ret.tail expected=%d actual=%d\n", (int)((int16_t)(769)), (int)(r.tail));
        exit(1);
    }
    }
    printf("ABI_OK seed=3003 checks=%d\n", g_abi_checks);
    return 0;
}
