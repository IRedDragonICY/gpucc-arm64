/* Auto-generated ABI caller (seed=7001) */
#include "abi_common.h"

int g_abi_checks = 0;

static SCbMix cb1_impl(int32_t a, SCbMix m, double d, SCbLarge l, float f) {
    g_abi_checks++;
    if ((a) != ((int32_t)(759852314))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb1_impl side=caller_cb param=a expected=%d actual=%d\n", (int)((int32_t)(759852314)), (int)(a));
        exit(1);
    }
    g_abi_checks++;
    if ((m.i) != ((int32_t)(-126331905))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb1_impl side=caller_cb param=m.i expected=%d actual=%d\n", (int)((int32_t)(-126331905)), (int)(m.i));
        exit(1);
    }
    g_abi_checks++;
    if ((m.f) != (101.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb1_impl side=caller_cb param=m.f expected=%.6f actual=%.6f\n", (double)(101.875000f), (double)(m.f));
        exit(1);
    }
    g_abi_checks++;
    if ((m.d) != (322.26562500)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb1_impl side=caller_cb param=m.d expected=%.8f actual=%.8f\n", (double)(322.26562500), (double)(m.d));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (-366.75000000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb1_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(-366.75000000), (double)(d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.a) != (-393.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb1_impl side=caller_cb param=l.a expected=%.8f actual=%.8f\n", (double)(-393.18750000), (double)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (-523.23437500)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb1_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(-523.23437500), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != (-777.25000000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb1_impl side=caller_cb param=l.c expected=%.8f actual=%.8f\n", (double)(-777.25000000), (double)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((f) != (156.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb1_impl side=caller_cb param=f expected=%.6f actual=%.6f\n", (double)(156.375000f), (double)(f));
        exit(1);
    }
    return (SCbMix){ .i = (int32_t)(-327507261), .f = -177.375000f, .d = -570.59375000 };
}

static SCbLarge cb2_impl(SCbLarge l, int64_t k, SCbMix m, double d) {
    g_abi_checks++;
    if ((l.a) != (444.31250000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb2_impl side=caller_cb param=l.a expected=%.8f actual=%.8f\n", (double)(444.31250000), (double)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (-972.10937500)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb2_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(-972.10937500), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != (-997.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb2_impl side=caller_cb param=l.c expected=%.8f actual=%.8f\n", (double)(-997.18750000), (double)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((k) != ((int64_t)(-166604720014996694LL))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb2_impl side=caller_cb param=k expected=%lld actual=%lld\n", (long long)((int64_t)(-166604720014996694LL)), (long long)(k));
        exit(1);
    }
    g_abi_checks++;
    if ((m.i) != ((int32_t)(-898395245))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb2_impl side=caller_cb param=m.i expected=%d actual=%d\n", (int)((int32_t)(-898395245)), (int)(m.i));
        exit(1);
    }
    g_abi_checks++;
    if ((m.f) != (-31.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb2_impl side=caller_cb param=m.f expected=%.6f actual=%.6f\n", (double)(-31.000000f), (double)(m.f));
        exit(1);
    }
    g_abi_checks++;
    if ((m.d) != (516.06250000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb2_impl side=caller_cb param=m.d expected=%.8f actual=%.8f\n", (double)(516.06250000), (double)(m.d));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (-528.18750000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=cb2_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(-528.18750000), (double)(d));
        exit(1);
    }
    return (SCbLarge){ .a = 661.37500000, .b = 168.18750000, .c = 833.67187500 };
}

int main(void) {
    { SInt r = abi_small_0((int32_t)(737429759), (SInt){ .a = (int64_t)(-143811452955012043LL), .b = (uint64_t)(1055698932704949222ULL) }, 627.46875000, (SSse){ .a = 225.375000f, .b = 142.062500f, .c = -5.812500f }, 152.812500f, (SMixA){ .d = -581.00000000, .i = (int32_t)(929793112), .f = 21.187500f }, (int64_t)(235846149263881824LL), (SMixB){ .x = (int16_t)(27187), .y = (uint16_t)(6758U), .z = 235.062500f, .w = 216.000000f });
    g_abi_checks++;
    if ((r.a) != ((int64_t)(-234222762688828156LL))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_0 side=caller param=ret.a expected=%lld actual=%lld\n", (long long)((int64_t)(-234222762688828156LL)), (long long)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((uint64_t)(334667134257478745ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_0 side=caller param=ret.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(334667134257478745ULL)), (unsigned long long)(r.b));
        exit(1);
    }
    }
    { SSse r = abi_small_1((int32_t)(143801580), (SSse){ .a = -12.062500f, .b = 136.500000f, .c = 109.125000f }, -425.40625000, (SMixA){ .d = -193.14062500, .i = (int32_t)(-5093378), .f = -78.562500f }, 77.562500f, (SMixB){ .x = (int16_t)(19874), .y = (uint16_t)(18705U), .z = -6.062500f, .w = -87.500000f }, (int64_t)(9217628351592334LL), (SInt){ .a = (int64_t)(82626435689025009LL), .b = (uint64_t)(70913837001887865ULL) });
    g_abi_checks++;
    if ((r.a) != (231.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_1 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(231.062500f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-14.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_1 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(-14.750000f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (135.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_1 side=caller param=ret.c expected=%.6f actual=%.6f\n", (double)(135.875000f), (double)(r.c));
        exit(1);
    }
    }
    { SMixA r = abi_small_2((int32_t)(-747315642), (SMixA){ .d = -95.15625000, .i = (int32_t)(-323057982), .f = -62.875000f }, -256.31250000, (SMixB){ .x = (int16_t)(6877), .y = (uint16_t)(36362U), .z = 109.437500f, .w = 115.187500f }, 86.000000f, (SInt){ .a = (int64_t)(203043109943500775LL), .b = (uint64_t)(70004065648837615ULL) }, (int64_t)(-215255362752614955LL), (SSse){ .a = -104.625000f, .b = 15.187500f, .c = 102.187500f });
    g_abi_checks++;
    if ((r.d) != (774.35937500)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_2 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(774.35937500), (double)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.i) != ((int32_t)(211137290))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_2 side=caller param=ret.i expected=%d actual=%d\n", (int)((int32_t)(211137290)), (int)(r.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (174.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_2 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(174.375000f), (double)(r.f));
        exit(1);
    }
    }
    { SMixB r = abi_small_3((int32_t)(278432627), (SMixB){ .x = (int16_t)(20436), .y = (uint16_t)(43643U), .z = -61.625000f, .w = -75.062500f }, -599.14062500, (SInt){ .a = (int64_t)(-5998609161490078LL), .b = (uint64_t)(18467775312678770ULL) }, 222.187500f, (SSse){ .a = 79.312500f, .b = 253.687500f, .c = 162.187500f }, (int64_t)(110239887823309378LL), (SMixA){ .d = -716.07812500, .i = (int32_t)(-133189523), .f = 222.812500f });
    g_abi_checks++;
    if ((r.x) != ((int16_t)(-27722))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_3 side=caller param=ret.x expected=%d actual=%d\n", (int)((int16_t)(-27722)), (int)(r.x));
        exit(1);
    }
    g_abi_checks++;
    if ((r.y) != ((uint16_t)(53404U))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_3 side=caller param=ret.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(53404U)), (unsigned int)(r.y));
        exit(1);
    }
    g_abi_checks++;
    if ((r.z) != (-184.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_3 side=caller param=ret.z expected=%.6f actual=%.6f\n", (double)(-184.250000f), (double)(r.z));
        exit(1);
    }
    g_abi_checks++;
    if ((r.w) != (79.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_small_3 side=caller param=ret.w expected=%.6f actual=%.6f\n", (double)(79.375000f), (double)(r.w));
        exit(1);
    }
    }
    { SLargeA r = abi_large_0((int64_t)(73217711418878100LL), (int32_t)(-284460497), (SLargeB){ .a = -901.89062500, .b = (int64_t)(52150156061699683LL), .c = 869.64062500, .d = (uint64_t)(887027473852878947ULL), .e = (int32_t)(237799234), .f = -131.375000f }, (uint16_t)(44026U), -459.20312500, (int8_t)(66), (uint64_t)(1003091659423009230ULL), (int32_t)(129462808), -86.875000f, (int64_t)(167773905212240496LL), (SLargeA){ .a = 815.59375000, .b = 369.68750000, .c = 497.07812500 }, -423.29687500);
    g_abi_checks++;
    if ((r.a) != (125.79687500)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_large_0 side=caller param=ret.a expected=%.8f actual=%.8f\n", (double)(125.79687500), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-707.03125000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_large_0 side=caller param=ret.b expected=%.8f actual=%.8f\n", (double)(-707.03125000), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (243.82812500)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_large_0 side=caller param=ret.c expected=%.8f actual=%.8f\n", (double)(243.82812500), (double)(r.c));
        exit(1);
    }
    }
    { SLargeB r = abi_large_1((int64_t)(-138553915987857133LL), (int32_t)(537022659), (SLargeA){ .a = 77.90625000, .b = 160.96875000, .c = -903.35937500 }, (uint16_t)(22231U), 32.20312500, (int8_t)(117), (uint64_t)(578717987963139456ULL), (int32_t)(266405913), 168.312500f, (int64_t)(-172497329925715361LL), (SLargeB){ .a = 595.95312500, .b = (int64_t)(183681638241232230LL), .c = 520.28125000, .d = (uint64_t)(686162060463792816ULL), .e = (int32_t)(-283739973), .f = -39.250000f }, -585.26562500);
    g_abi_checks++;
    if ((r.a) != (444.01562500)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_large_1 side=caller param=ret.a expected=%.8f actual=%.8f\n", (double)(444.01562500), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((int64_t)(276013927433184713LL))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_large_1 side=caller param=ret.b expected=%lld actual=%lld\n", (long long)((int64_t)(276013927433184713LL)), (long long)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (-822.60937500)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_large_1 side=caller param=ret.c expected=%.8f actual=%.8f\n", (double)(-822.60937500), (double)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((uint64_t)(979473096774030349ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_large_1 side=caller param=ret.d expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(979473096774030349ULL)), (unsigned long long)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != ((int32_t)(160501042))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_large_1 side=caller param=ret.e expected=%d actual=%d\n", (int)((int32_t)(160501042)), (int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (150.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_large_1 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(150.437500f), (double)(r.f));
        exit(1);
    }
    }
    { SBf0 arg = (SBf0){ .a = 127U, .b = (511), .c = 4095U, .d = (1), .e = 536870911U, .x = 605.35937500, .y = (int64_t)(-185934126246418799LL) };
      SBf0 inout = arg;
      SBf0 r = abi_bitfield_0(arg, &inout, (int32_t)(662452257), -302.76562500);
    g_abi_checks++;
    if ((inout.a) != (127U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(127U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((-1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != ((16777215))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=inout_mut.d expected=%d actual=%d\n", (int)((16777215)), (int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.e) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=inout_mut.e expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.e));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.x) != (524.20312500)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=inout_mut.x expected=%.8f actual=%.8f\n", (double)(524.20312500), (double)(inout.x));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.y) != ((int64_t)(-48619382768316615LL))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=inout_mut.y expected=%lld actual=%lld\n", (long long)((int64_t)(-48619382768316615LL)), (long long)(inout.y));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (127U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(127U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((511))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((511)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=ret.d expected=%d actual=%d\n", (int)((1)), (int)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != (219549847U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=ret.e expected=%u actual=%u\n", (unsigned int)(219549847U), (unsigned int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.x) != (-744.40625000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=ret.x expected=%.8f actual=%.8f\n", (double)(-744.40625000), (double)(r.x));
        exit(1);
    }
    g_abi_checks++;
    if ((r.y) != ((int64_t)(-265607303447662642LL))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_0 side=caller param=ret.y expected=%lld actual=%lld\n", (long long)((int64_t)(-265607303447662642LL)), (long long)(r.y));
        exit(1);
    }
    }
    { SBf1 arg = (SBf1){ .a = 31U, .b = (-12), .c = (-4096), .d = 1U, .tail = (int16_t)(18828) };
      SBf1 inout = arg;
      SBf1 r = abi_bitfield_1(arg, &inout, (int32_t)(314983920), 96.07812500);
    g_abi_checks++;
    if ((inout.a) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_1 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_1 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != ((-4096))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_1 side=caller param=inout_mut.c expected=%d actual=%d\n", (int)((-4096)), (int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != (233885U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_1 side=caller param=inout_mut.d expected=%u actual=%u\n", (unsigned int)(233885U), (unsigned int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.tail) != ((int16_t)(-21301))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_1 side=caller param=inout_mut.tail expected=%d actual=%d\n", (int)((int16_t)(-21301)), (int)(inout.tail));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (63U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_1 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(63U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_1 side=caller param=ret.b expected=%d actual=%d\n", (int)((1)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((3713))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_1 side=caller param=ret.c expected=%d actual=%d\n", (int)((3713)), (int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (387390U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_1 side=caller param=ret.d expected=%u actual=%u\n", (unsigned int)(387390U), (unsigned int)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.tail) != ((int16_t)(-17327))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_1 side=caller param=ret.tail expected=%d actual=%d\n", (int)((int16_t)(-17327)), (int)(r.tail));
        exit(1);
    }
    }
    { SBf2 arg = (SBf2){ .a = 1023U, .b = (-337), .c = 0U, .d = 589.53125000 };
      SBf2 inout = arg;
      SBf2 r = abi_bitfield_2(arg, &inout, (int32_t)(441600969), -208.15625000);
    g_abi_checks++;
    if ((inout.a) != (1023U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_2 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(1023U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_2 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (32767U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_2 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(32767U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != (956.53125000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_2 side=caller param=inout_mut.d expected=%.8f actual=%.8f\n", (double)(956.53125000), (double)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (1023U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_2 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(1023U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_2 side=caller param=ret.b expected=%d actual=%d\n", (int)((0)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_2 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (822.28125000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_bitfield_2 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(822.28125000), (double)(r.d));
        exit(1);
    }
    }
    { int64_t r = abi_deep_spill_all((int8_t)(-40), (uint8_t)(2U), (int16_t)(8675), (uint16_t)(36130U), (int32_t)(993421186), (SSpillInt16){ .a = (int64_t)(182599185567111092LL), .b = (uint64_t)(798832655188603458ULL) }, (uint32_t)(3842304827U), (int64_t)(-50455800748365350LL), (uint64_t)(474831933909572190ULL), (_Bool)1, -131.812500f, -578.12500000, -233.250000f, 821.57812500, -15.875000f, 958.87500000, -215.500000f, (SSpillSse16){ .a = -611.79687500, .b = -824.70312500 }, 950.50000000, -248.000000f, 746.56250000, (SSpillMix16){ .d = -762.21875000, .c = (int8_t)(-35), .s = (int16_t)(-777) }, (int32_t)(150394088), -336.43750000);
    g_abi_checks++;
    if ((r) != ((int64_t)(77859777845774404LL))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_deep_spill_all side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(77859777845774404LL)), (long long)(r));
        exit(1);
    }
    }
    { double r = abi_deep_spill_rand((int32_t)(161545797), (uint8_t)(71U), (uint32_t)(2349079658U), 238.375000f, (SSpillSse16){ .a = 837.59375000, .b = 190.17187500 }, (uint8_t)(97U), (uint16_t)(43981U), (uint64_t)(922718763813923169ULL), (uint16_t)(49912U), (int32_t)(-946634634), (int16_t)(20155), (SSpillSse16){ .a = 961.12500000, .b = -753.54687500 }, -158.000000f, (int32_t)(-289041309), (int16_t)(-5819), (int8_t)(-61), (SSpillInt16){ .a = (int64_t)(-276333654120427726LL), .b = (uint64_t)(556298868044102401ULL) }, (uint16_t)(1690U));
    g_abi_checks++;
    if ((r) != (-583.39062500)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_deep_spill_rand side=caller param=ret expected=%.8f actual=%.8f\n", (double)(-583.39062500), (double)(r));
        exit(1);
    }
    }
    { int64_t r = abi_variadic_mix("dldidllsdidilddiddls", (int32_t)(674904492), -755.46875000, (int64_t)(-278291505334045011LL), -71.79687500, 269.37500000, (long long)(-219856283837218448LL), 139.14062500, (int)(144648650), 980.89062500, (long long)(-17925774556741589LL), (long long)(68646824020934815LL), "vstr_7001_7", -111.53125000, (int)(52229389), -720.57812500, (int)(-306605239), (long long)(-93382944963350089LL), -849.20312500, 947.96875000, (int)(-851757232), -41.54687500, 938.14062500, (long long)(-75551412024699662LL), "vstr_7001_19");
    g_abi_checks++;
    if ((r) != ((int64_t)(200460701311075635LL))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_variadic_mix side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(200460701311075635LL)), (long long)(r));
        exit(1);
    }
    }
    { SCbMix r = abi_callback_dispatch(cb1_impl, cb2_impl, (int32_t)(-467271539), 287.01562500);
    g_abi_checks++;
    if ((r.i) != ((int32_t)(-2475025))) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_callback_dispatch side=caller param=ret.i expected=%d actual=%d\n", (int)((int32_t)(-2475025)), (int)(r.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (247.625000f)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_callback_dispatch side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(247.625000f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (344.12500000)) {
        fprintf(stderr, "ABI_FAIL seed=7001 func=abi_callback_dispatch side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(344.12500000), (double)(r.d));
        exit(1);
    }
    }
    printf("ABI_OK seed=7001 checks=%d\n", g_abi_checks);
    return 0;
}
