/* Auto-generated ABI caller (seed=3002) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SBf0 arg = (SBf0){ .a = 0U, .b = (63), .c = 255U, .d = (-1024) };
      SBf0 inout = arg;
      SBf0 r = abi_bitfield_0(arg, &inout, (int32_t)(-569351087), -935.21875000);
    g_abi_checks++;
    if ((inout.a) != (15U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_0 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(15U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_0 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (108U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_0 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(108U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != ((-404))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_0 side=caller param=inout_mut.d expected=%d actual=%d\n", (int)((-404)), (int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (15U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_0 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(15U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((-1)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_0 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((-1024))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_0 side=caller param=ret.d expected=%d actual=%d\n", (int)((-1024)), (int)(r.d));
        exit(1);
    }
    }
    { SBf1 arg = (SBf1){ .a = 1U, .b = (174), .c = 4095U, .d = (-16777216), .e = 230447450U, .x = 710.15625000, .y = (int64_t)(29970205675693249LL) };
      SBf1 inout = arg;
      SBf1 r = abi_bitfield_1(arg, &inout, (int32_t)(-969565761), 66.67187500);
    g_abi_checks++;
    if ((inout.a) != (63U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(63U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=inout_mut.d expected=%d actual=%d\n", (int)((0)), (int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.e) != (268435455U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=inout_mut.e expected=%u actual=%u\n", (unsigned int)(268435455U), (unsigned int)(inout.e));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.x) != (-51.42187500)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=inout_mut.x expected=%.8f actual=%.8f\n", (double)(-51.42187500), (double)(inout.x));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.y) != ((int64_t)(123235211651658159LL))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=inout_mut.y expected=%lld actual=%lld\n", (long long)((int64_t)(123235211651658159LL)), (long long)(inout.y));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((-512))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=ret.b expected=%d actual=%d\n", (int)((-512)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (1328U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(1328U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((8158466))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=ret.d expected=%d actual=%d\n", (int)((8158466)), (int)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != (73087520U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=ret.e expected=%u actual=%u\n", (unsigned int)(73087520U), (unsigned int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.x) != (-833.14062500)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=ret.x expected=%.8f actual=%.8f\n", (double)(-833.14062500), (double)(r.x));
        exit(1);
    }
    g_abi_checks++;
    if ((r.y) != ((int64_t)(71484562208990342LL))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_1 side=caller param=ret.y expected=%lld actual=%lld\n", (long long)((int64_t)(71484562208990342LL)), (long long)(r.y));
        exit(1);
    }
    }
    { SBf2 arg = (SBf2){ .a = 1023U, .b = (-4096), .c = 32767U, .d = 1.46875000 };
      SBf2 inout = arg;
      SBf2 r = abi_bitfield_2(arg, &inout, (int32_t)(196090943), 366.78125000);
    g_abi_checks++;
    if ((inout.a) != (1023U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_2 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(1023U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_2 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (23562U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_2 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(23562U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != (946.37500000)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_2 side=caller param=inout_mut.d expected=%.8f actual=%.8f\n", (double)(946.37500000), (double)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (1023U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_2 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(1023U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((-4096))) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_2 side=caller param=ret.b expected=%d actual=%d\n", (int)((-4096)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_2 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (741.64062500)) {
        fprintf(stderr, "ABI_FAIL seed=3002 func=abi_bitfield_2 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(741.64062500), (double)(r.d));
        exit(1);
    }
    }
    printf("ABI_OK seed=3002 checks=%d\n", g_abi_checks);
    return 0;
}
