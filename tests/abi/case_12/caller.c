/* Auto-generated ABI caller (seed=3001) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SBf0 arg = (SBf0){ .a = 1023U, .b = (-1), .c = 0U, .d = -144.70312500 };
      SBf0 inout = arg;
      SBf0 r = abi_bitfield_0(arg, &inout, (int32_t)(745176190), 168.46875000);
    g_abi_checks++;
    if ((inout.a) != (1023U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_0 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(1023U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((-4096))) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_0 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((-4096)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (12229U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_0 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(12229U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != (592.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_0 side=caller param=inout_mut.d expected=%.8f actual=%.8f\n", (double)(592.18750000), (double)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (665U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_0 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(665U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((-4096))) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((-4096)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (14250U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_0 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(14250U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (589.06250000)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_0 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(589.06250000), (double)(r.d));
        exit(1);
    }
    }
    { SBf1 arg = (SBf1){ .a = 1U, .b = (0), .c = 405U, .d = (-1) };
      SBf1 inout = arg;
      SBf1 r = abi_bitfield_1(arg, &inout, (int32_t)(728313024), -181.71875000);
    g_abi_checks++;
    if ((inout.a) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_1 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_1 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((-1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (511U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_1 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(511U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_1 side=caller param=inout_mut.d expected=%d actual=%d\n", (int)((1)), (int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_1 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_1 side=caller param=ret.b expected=%d actual=%d\n", (int)((0)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (255U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_1 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(255U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_1 side=caller param=ret.d expected=%d actual=%d\n", (int)((1)), (int)(r.d));
        exit(1);
    }
    }
    { SBf2 arg = (SBf2){ .flag = 0U, .s1 = (0), .u31 = 1U, .s31 = (1073741823), .u17 = 102394U };
      SBf2 inout = arg;
      SBf2 r = abi_bitfield_2(arg, &inout, (int32_t)(668130689), -710.34375000);
    g_abi_checks++;
    if ((inout.flag) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_2 side=caller param=inout_mut.flag expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.flag));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.s1) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_2 side=caller param=inout_mut.s1 expected=%d actual=%d\n", (int)((-1)), (int)(inout.s1));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.u31) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_2 side=caller param=inout_mut.u31 expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.u31));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.s31) != ((-1073741824))) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_2 side=caller param=inout_mut.s31 expected=%d actual=%d\n", (int)((-1073741824)), (int)(inout.s31));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.u17) != (131071U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_2 side=caller param=inout_mut.u17 expected=%u actual=%u\n", (unsigned int)(131071U), (unsigned int)(inout.u17));
        exit(1);
    }
    g_abi_checks++;
    if ((r.flag) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_2 side=caller param=ret.flag expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(r.flag));
        exit(1);
    }
    g_abi_checks++;
    if ((r.s1) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_2 side=caller param=ret.s1 expected=%d actual=%d\n", (int)((0)), (int)(r.s1));
        exit(1);
    }
    g_abi_checks++;
    if ((r.u31) != (1073741823U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_2 side=caller param=ret.u31 expected=%u actual=%u\n", (unsigned int)(1073741823U), (unsigned int)(r.u31));
        exit(1);
    }
    g_abi_checks++;
    if ((r.s31) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_2 side=caller param=ret.s31 expected=%d actual=%d\n", (int)((0)), (int)(r.s31));
        exit(1);
    }
    g_abi_checks++;
    if ((r.u17) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3001 func=abi_bitfield_2 side=caller param=ret.u17 expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(r.u17));
        exit(1);
    }
    }
    printf("ABI_OK seed=3001 checks=%d\n", g_abi_checks);
    return 0;
}
