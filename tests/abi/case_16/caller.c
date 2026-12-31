/* Auto-generated ABI caller (seed=3005) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SBf0 arg = (SBf0){ .a = 16U, .b = (-1), .c = 2047U, .d = (0), .e = 0U, .x = -599.21875000, .y = (int64_t)(173177058825465967LL) };
      SBf0 inout = arg;
      SBf0 r = abi_bitfield_0(arg, &inout, (int32_t)(-71147379), -537.84375000);
    g_abi_checks++;
    if ((inout.a) != (63U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(63U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((45))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((45)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != ((13786552))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=inout_mut.d expected=%d actual=%d\n", (int)((13786552)), (int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.e) != (268435455U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=inout_mut.e expected=%u actual=%u\n", (unsigned int)(268435455U), (unsigned int)(inout.e));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.x) != (-846.15625000)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=inout_mut.x expected=%.8f actual=%.8f\n", (double)(-846.15625000), (double)(inout.x));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.y) != ((int64_t)(235238986287168674LL))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=inout_mut.y expected=%lld actual=%lld\n", (long long)((int64_t)(235238986287168674LL)), (long long)(inout.y));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (69U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(69U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((0)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (4095U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(4095U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((4924781))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=ret.d expected=%d actual=%d\n", (int)((4924781)), (int)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != (411091417U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=ret.e expected=%u actual=%u\n", (unsigned int)(411091417U), (unsigned int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.x) != (103.62500000)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=ret.x expected=%.8f actual=%.8f\n", (double)(103.62500000), (double)(r.x));
        exit(1);
    }
    g_abi_checks++;
    if ((r.y) != ((int64_t)(140140493663199444LL))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_0 side=caller param=ret.y expected=%lld actual=%lld\n", (long long)((int64_t)(140140493663199444LL)), (long long)(r.y));
        exit(1);
    }
    }
    { SBf1 arg = (SBf1){ .a = 4U, .b = (-1), .c = (-4096), .d = 524287U, .tail = (int16_t)(-16544) };
      SBf1 inout = arg;
      SBf1 r = abi_bitfield_1(arg, &inout, (int32_t)(-848778815), 607.42187500);
    g_abi_checks++;
    if ((inout.a) != (31U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_1 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(31U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((15))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_1 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((15)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_1 side=caller param=inout_mut.c expected=%d actual=%d\n", (int)((1)), (int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != (262143U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_1 side=caller param=inout_mut.d expected=%u actual=%u\n", (unsigned int)(262143U), (unsigned int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.tail) != ((int16_t)(1524))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_1 side=caller param=inout_mut.tail expected=%d actual=%d\n", (int)((int16_t)(1524)), (int)(inout.tail));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (31U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_1 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(31U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((-16))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_1 side=caller param=ret.b expected=%d actual=%d\n", (int)((-16)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_1 side=caller param=ret.c expected=%d actual=%d\n", (int)((-1)), (int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (524287U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_1 side=caller param=ret.d expected=%u actual=%u\n", (unsigned int)(524287U), (unsigned int)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.tail) != ((int16_t)(29159))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_1 side=caller param=ret.tail expected=%d actual=%d\n", (int)((int16_t)(29159)), (int)(r.tail));
        exit(1);
    }
    }
    { SBf2 arg = (SBf2){ .flag = 0U, .s1 = (0), .u31 = 2147483647U, .s31 = (0), .u17 = 1U };
      SBf2 inout = arg;
      SBf2 r = abi_bitfield_2(arg, &inout, (int32_t)(-17965845), 876.59375000);
    g_abi_checks++;
    if ((inout.flag) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_2 side=caller param=inout_mut.flag expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.flag));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.s1) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_2 side=caller param=inout_mut.s1 expected=%d actual=%d\n", (int)((0)), (int)(inout.s1));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.u31) != (2147483647U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_2 side=caller param=inout_mut.u31 expected=%u actual=%u\n", (unsigned int)(2147483647U), (unsigned int)(inout.u31));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.s31) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_2 side=caller param=inout_mut.s31 expected=%d actual=%d\n", (int)((1)), (int)(inout.s31));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.u17) != (65535U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_2 side=caller param=inout_mut.u17 expected=%u actual=%u\n", (unsigned int)(65535U), (unsigned int)(inout.u17));
        exit(1);
    }
    g_abi_checks++;
    if ((r.flag) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_2 side=caller param=ret.flag expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(r.flag));
        exit(1);
    }
    g_abi_checks++;
    if ((r.s1) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_2 side=caller param=ret.s1 expected=%d actual=%d\n", (int)((0)), (int)(r.s1));
        exit(1);
    }
    g_abi_checks++;
    if ((r.u31) != (1073741823U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_2 side=caller param=ret.u31 expected=%u actual=%u\n", (unsigned int)(1073741823U), (unsigned int)(r.u31));
        exit(1);
    }
    g_abi_checks++;
    if ((r.s31) != ((1073741823))) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_2 side=caller param=ret.s31 expected=%d actual=%d\n", (int)((1073741823)), (int)(r.s31));
        exit(1);
    }
    g_abi_checks++;
    if ((r.u17) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3005 func=abi_bitfield_2 side=caller param=ret.u17 expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(r.u17));
        exit(1);
    }
    }
    printf("ABI_OK seed=3005 checks=%d\n", g_abi_checks);
    return 0;
}
