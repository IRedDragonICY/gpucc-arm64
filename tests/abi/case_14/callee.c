/* Auto-generated ABI callee (seed=3003) */
#include "abi_common.h"

SBf0 abi_bitfield_0(SBf0 byval, SBf0 *byptr, int32_t tag, double dx) {
    g_abi_checks++;
    if ((byval.flag) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=byval.flag expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(byval.flag));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.s1) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=byval.s1 expected=%d actual=%d\n", (int)((0)), (int)(byval.s1));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.u31) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=byval.u31 expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(byval.u31));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.s31) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=byval.s31 expected=%d actual=%d\n", (int)((0)), (int)(byval.s31));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.u17) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=byval.u17 expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(byval.u17));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).flag) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=byptr.flag expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)((*byptr).flag));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).s1) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=byptr.s1 expected=%d actual=%d\n", (int)((0)), (int)((*byptr).s1));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).u31) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=byptr.u31 expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)((*byptr).u31));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).s31) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=byptr.s31 expected=%d actual=%d\n", (int)((0)), (int)((*byptr).s31));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).u17) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=byptr.u17 expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)((*byptr).u17));
        exit(1);
    }
    g_abi_checks++;
    if ((tag) != ((int32_t)(371143751))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=tag expected=%d actual=%d\n", (int)((int32_t)(371143751)), (int)(tag));
        exit(1);
    }
    g_abi_checks++;
    if ((dx) != (-715.15625000)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_0 side=callee param=dx expected=%.8f actual=%.8f\n", (double)(-715.15625000), (double)(dx));
        exit(1);
    }
    byptr->flag = 1U;
    byptr->s1 = (0);
    byptr->u31 = 0U;
    byptr->s31 = (1073741823);
    byptr->u17 = 131071U;
    return (SBf0){ .flag = 0U, .s1 = (-1), .u31 = 1073741823U, .s31 = (-403402387), .u17 = 1U };
}

SBf1 abi_bitfield_1(SBf1 byval, SBf1 *byptr, int32_t tag, double dx) {
    g_abi_checks++;
    if ((byval.a) != (23U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=callee param=byval.a expected=%u actual=%u\n", (unsigned int)(23U), (unsigned int)(byval.a));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=callee param=byval.b expected=%d actual=%d\n", (int)((0)), (int)(byval.b));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.c) != (255U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=callee param=byval.c expected=%u actual=%u\n", (unsigned int)(255U), (unsigned int)(byval.c));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.d) != ((-1024))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=callee param=byval.d expected=%d actual=%d\n", (int)((-1024)), (int)(byval.d));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).a) != (23U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=callee param=byptr.a expected=%u actual=%u\n", (unsigned int)(23U), (unsigned int)((*byptr).a));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=callee param=byptr.b expected=%d actual=%d\n", (int)((0)), (int)((*byptr).b));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).c) != (255U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=callee param=byptr.c expected=%u actual=%u\n", (unsigned int)(255U), (unsigned int)((*byptr).c));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).d) != ((-1024))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=callee param=byptr.d expected=%d actual=%d\n", (int)((-1024)), (int)((*byptr).d));
        exit(1);
    }
    g_abi_checks++;
    if ((tag) != ((int32_t)(845516783))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=callee param=tag expected=%d actual=%d\n", (int)((int32_t)(845516783)), (int)(tag));
        exit(1);
    }
    g_abi_checks++;
    if ((dx) != (788.37500000)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_1 side=callee param=dx expected=%.8f actual=%.8f\n", (double)(788.37500000), (double)(dx));
        exit(1);
    }
    byptr->a = 1U;
    byptr->b = (1);
    byptr->c = 1U;
    byptr->d = (1023);
    return (SBf1){ .a = 1U, .b = (1), .c = 0U, .d = (1) };
}

SBf2 abi_bitfield_2(SBf2 byval, SBf2 *byptr, int32_t tag, double dx) {
    g_abi_checks++;
    if ((byval.a) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=byval.a expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(byval.a));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=byval.b expected=%d actual=%d\n", (int)((1)), (int)(byval.b));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.c) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=byval.c expected=%d actual=%d\n", (int)((1)), (int)(byval.c));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.d) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=byval.d expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(byval.d));
        exit(1);
    }
    g_abi_checks++;
    if ((byval.tail) != ((int16_t)(17439))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=byval.tail expected=%d actual=%d\n", (int)((int16_t)(17439)), (int)(byval.tail));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).a) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=byptr.a expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)((*byptr).a));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=byptr.b expected=%d actual=%d\n", (int)((1)), (int)((*byptr).b));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).c) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=byptr.c expected=%d actual=%d\n", (int)((1)), (int)((*byptr).c));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).d) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=byptr.d expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)((*byptr).d));
        exit(1);
    }
    g_abi_checks++;
    if (((*byptr).tail) != ((int16_t)(17439))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=byptr.tail expected=%d actual=%d\n", (int)((int16_t)(17439)), (int)((*byptr).tail));
        exit(1);
    }
    g_abi_checks++;
    if ((tag) != ((int32_t)(-95240258))) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=tag expected=%d actual=%d\n", (int)((int32_t)(-95240258)), (int)(tag));
        exit(1);
    }
    g_abi_checks++;
    if ((dx) != (-812.12500000)) {
        fprintf(stderr, "ABI_FAIL seed=3003 func=abi_bitfield_2 side=callee param=dx expected=%.8f actual=%.8f\n", (double)(-812.12500000), (double)(dx));
        exit(1);
    }
    byptr->a = 63U;
    byptr->b = (1);
    byptr->c = (4095);
    byptr->d = 524287U;
    byptr->tail = (int16_t)(18045);
    return (SBf2){ .a = 0U, .b = (0), .c = (-4096), .d = 262143U, .tail = (int16_t)(769) };
}

