/* Auto-generated ABI caller (seed=7003) */
#include "abi_common.h"

int g_abi_checks = 0;

static SCbMix cb1_impl(int32_t a, SCbMix m, double d, SCbLarge l, float f) {
    g_abi_checks++;
    if ((a) != ((int32_t)(142001927))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=a expected=%d actual=%d\n", (int)((int32_t)(142001927)), (int)(a));
        exit(1);
    }
    g_abi_checks++;
    if ((m.a) != (40.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=m.a expected=%.6f actual=%.6f\n", (double)(40.000000f), (double)(m.a));
        exit(1);
    }
    g_abi_checks++;
    if ((m.i) != ((int32_t)(655457162))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=m.i expected=%d actual=%d\n", (int)((int32_t)(655457162)), (int)(m.i));
        exit(1);
    }
    g_abi_checks++;
    if ((m.b) != (-31.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=m.b expected=%.6f actual=%.6f\n", (double)(-31.562500f), (double)(m.b));
        exit(1);
    }
    g_abi_checks++;
    if ((m.c) != (-92.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=m.c expected=%.6f actual=%.6f\n", (double)(-92.187500f), (double)(m.c));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (-512.43750000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(-512.43750000), (double)(d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.a) != ((int64_t)(-228027882418922635LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=l.a expected=%lld actual=%lld\n", (long long)((int64_t)(-228027882418922635LL)), (long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (523.64062500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(523.64062500), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((uint32_t)(2055937360U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=l.c expected=%u actual=%u\n", (unsigned int)((uint32_t)(2055937360U)), (unsigned int)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((l.d) != (43.687500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=l.d expected=%.6f actual=%.6f\n", (double)(43.687500f), (double)(l.d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.e) != ((int16_t)(25611))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=l.e expected=%d actual=%d\n", (int)((int16_t)(25611)), (int)(l.e));
        exit(1);
    }
    g_abi_checks++;
    if ((l.f) != ((int64_t)(201490248196778434LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=l.f expected=%lld actual=%lld\n", (long long)((int64_t)(201490248196778434LL)), (long long)(l.f));
        exit(1);
    }
    g_abi_checks++;
    if ((f) != (-87.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb1_impl side=caller_cb param=f expected=%.6f actual=%.6f\n", (double)(-87.125000f), (double)(f));
        exit(1);
    }
    return (SCbMix){ .a = 204.250000f, .i = (int32_t)(150252666), .b = 160.375000f, .c = 254.750000f };
}

static SCbLarge cb2_impl(SCbLarge l, int64_t k, SCbMix m, double d) {
    g_abi_checks++;
    if ((l.a) != ((int64_t)(236163975366305745LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=l.a expected=%lld actual=%lld\n", (long long)((int64_t)(236163975366305745LL)), (long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (229.29687500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(229.29687500), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((uint32_t)(3328536943U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=l.c expected=%u actual=%u\n", (unsigned int)((uint32_t)(3328536943U)), (unsigned int)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((l.d) != (-141.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=l.d expected=%.6f actual=%.6f\n", (double)(-141.187500f), (double)(l.d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.e) != ((int16_t)(-20251))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=l.e expected=%d actual=%d\n", (int)((int16_t)(-20251)), (int)(l.e));
        exit(1);
    }
    g_abi_checks++;
    if ((l.f) != ((int64_t)(-287215386771245196LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=l.f expected=%lld actual=%lld\n", (long long)((int64_t)(-287215386771245196LL)), (long long)(l.f));
        exit(1);
    }
    g_abi_checks++;
    if ((k) != ((int64_t)(-257230483010804451LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=k expected=%lld actual=%lld\n", (long long)((int64_t)(-257230483010804451LL)), (long long)(k));
        exit(1);
    }
    g_abi_checks++;
    if ((m.a) != (-110.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=m.a expected=%.6f actual=%.6f\n", (double)(-110.062500f), (double)(m.a));
        exit(1);
    }
    g_abi_checks++;
    if ((m.i) != ((int32_t)(857582787))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=m.i expected=%d actual=%d\n", (int)((int32_t)(857582787)), (int)(m.i));
        exit(1);
    }
    g_abi_checks++;
    if ((m.b) != (226.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=m.b expected=%.6f actual=%.6f\n", (double)(226.062500f), (double)(m.b));
        exit(1);
    }
    g_abi_checks++;
    if ((m.c) != (13.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=m.c expected=%.6f actual=%.6f\n", (double)(13.375000f), (double)(m.c));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (-869.64062500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=cb2_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(-869.64062500), (double)(d));
        exit(1);
    }
    return (SCbLarge){ .a = (int64_t)(65070696374744548LL), .b = 262.95312500, .c = (uint32_t)(3360401939U), .d = 107.687500f, .e = (int16_t)(-19779), .f = (int64_t)(-245352624909500628LL) };
}

int main(void) {
    { SInt r = abi_small_0((int32_t)(523442496), (SInt){ .a = (int32_t)(-15922808), .b = (int32_t)(-220506841), .c = (int16_t)(16235), .d = (int8_t)(-112) }, -370.10937500, (SSse){ .a = -644.40625000, .b = 144.125000f }, 202.375000f, (SMixA){ .i = (int32_t)(24958313), .f = 24.625000f, .d = -781.03125000 }, (int64_t)(51660194906366619LL), (SMixB){ .x = (int16_t)(-9025), .y = (uint16_t)(32691U), .z = 41.312500f, .w = -254.437500f });
    g_abi_checks++;
    if ((r.a) != ((int32_t)(626178940))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=caller param=ret.a expected=%d actual=%d\n", (int)((int32_t)(626178940)), (int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((int32_t)(-868066468))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((int32_t)(-868066468)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((int16_t)(-2549))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=caller param=ret.c expected=%d actual=%d\n", (int)((int16_t)(-2549)), (int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((int8_t)(-56))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_0 side=caller param=ret.d expected=%d actual=%d\n", (int)((int8_t)(-56)), (int)(r.d));
        exit(1);
    }
    }
    { SSse r = abi_small_1((int32_t)(336856672), (SSse){ .a = 204.70312500, .b = -244.125000f }, 124.85937500, (SMixA){ .i = (int32_t)(-344967129), .f = 63.375000f, .d = -149.43750000 }, 146.000000f, (SMixB){ .x = (int16_t)(-22707), .y = (uint16_t)(50183U), .z = 234.875000f, .w = -37.625000f }, (int64_t)(-164314915175193205LL), (SInt){ .a = (int32_t)(368324451), .b = (int32_t)(-450675944), .c = (int16_t)(-14140), .d = (int8_t)(-69) });
    g_abi_checks++;
    if ((r.a) != (927.32812500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=caller param=ret.a expected=%.8f actual=%.8f\n", (double)(927.32812500), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (153.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_1 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(153.062500f), (double)(r.b));
        exit(1);
    }
    }
    { SMixA r = abi_small_2((int32_t)(519935209), (SMixA){ .i = (int32_t)(263185246), .f = 207.437500f, .d = 374.20312500 }, -729.37500000, (SMixB){ .x = (int16_t)(11234), .y = (uint16_t)(21502U), .z = 157.187500f, .w = -254.875000f }, -91.375000f, (SInt){ .a = (int32_t)(-831869324), .b = (int32_t)(-631365542), .c = (int16_t)(-2188), .d = (int8_t)(20) }, (int64_t)(55398986079162789LL), (SSse){ .a = -368.34375000, .b = 192.625000f });
    g_abi_checks++;
    if ((r.i) != ((int32_t)(445117180))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=caller param=ret.i expected=%d actual=%d\n", (int)((int32_t)(445117180)), (int)(r.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (126.750000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(126.750000f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (602.20312500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_2 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(602.20312500), (double)(r.d));
        exit(1);
    }
    }
    { SMixB r = abi_small_3((int32_t)(-455039652), (SMixB){ .x = (int16_t)(22747), .y = (uint16_t)(40210U), .z = -145.312500f, .w = -59.125000f }, 934.07812500, (SInt){ .a = (int32_t)(-396897622), .b = (int32_t)(900605788), .c = (int16_t)(394), .d = (int8_t)(73) }, 111.250000f, (SSse){ .a = 343.57812500, .b = -122.687500f }, (int64_t)(231635082748743949LL), (SMixA){ .i = (int32_t)(970986609), .f = 221.125000f, .d = -226.06250000 });
    g_abi_checks++;
    if ((r.x) != ((int16_t)(-26478))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=caller param=ret.x expected=%d actual=%d\n", (int)((int16_t)(-26478)), (int)(r.x));
        exit(1);
    }
    g_abi_checks++;
    if ((r.y) != ((uint16_t)(59806U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=caller param=ret.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(59806U)), (unsigned int)(r.y));
        exit(1);
    }
    g_abi_checks++;
    if ((r.z) != (-178.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=caller param=ret.z expected=%.6f actual=%.6f\n", (double)(-178.937500f), (double)(r.z));
        exit(1);
    }
    g_abi_checks++;
    if ((r.w) != (92.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_small_3 side=caller param=ret.w expected=%.6f actual=%.6f\n", (double)(92.875000f), (double)(r.w));
        exit(1);
    }
    }
    { SLargeA r = abi_large_0((int64_t)(99025872117798920LL), (int32_t)(545748058), (SLargeB){ .a = (int64_t)(-115928373167261379LL), .b = -532.04687500, .c = (int64_t)(-11282738366197604LL), .d = 883.39062500, .e = (uint32_t)(3810519828U), .f = -45.500000f, .g = (int64_t)(133951691169860223LL), .h = (uint64_t)(415651973953414442ULL) }, (uint16_t)(6976U), -788.92187500, (int8_t)(23), (uint64_t)(158623199607094746ULL), (int32_t)(-343408457), -78.187500f, (int64_t)(205308084084708888LL), (SLargeA){ .a = (uint64_t)(938261562125754484ULL), .b = (uint64_t)(845566796921683519ULL), .c = (uint8_t)(116U) }, 479.48437500);
    g_abi_checks++;
    if ((r.a) != ((uint64_t)(961343082179730122ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=caller param=ret.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(961343082179730122ULL)), (unsigned long long)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((uint64_t)(342258190892148324ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=caller param=ret.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(342258190892148324ULL)), (unsigned long long)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((uint8_t)(113U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_0 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(113U)), (unsigned int)(r.c));
        exit(1);
    }
    }
    { SLargeB r = abi_large_1((int64_t)(-264449693888025503LL), (int32_t)(-175519625), (SLargeA){ .a = (uint64_t)(102652024775727992ULL), .b = (uint64_t)(778495410312165629ULL), .c = (uint8_t)(21U) }, (uint16_t)(817U), 883.95312500, (int8_t)(78), (uint64_t)(663680428169316088ULL), (int32_t)(101497727), -95.687500f, (int64_t)(-191546634104655932LL), (SLargeB){ .a = (int64_t)(55486786155853657LL), .b = -401.20312500, .c = (int64_t)(-245660571727918651LL), .d = -198.51562500, .e = (uint32_t)(799861265U), .f = -38.125000f, .g = (int64_t)(-142570818985834959LL), .h = (uint64_t)(463866010173004568ULL) }, -109.71875000);
    g_abi_checks++;
    if ((r.a) != ((int64_t)(-117414407656410511LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=caller param=ret.a expected=%lld actual=%lld\n", (long long)((int64_t)(-117414407656410511LL)), (long long)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-244.39062500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=caller param=ret.b expected=%.8f actual=%.8f\n", (double)(-244.39062500), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((int64_t)(-193525844194877827LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=caller param=ret.c expected=%lld actual=%lld\n", (long long)((int64_t)(-193525844194877827LL)), (long long)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (-793.23437500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(-793.23437500), (double)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != ((uint32_t)(2975569023U))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=caller param=ret.e expected=%u actual=%u\n", (unsigned int)((uint32_t)(2975569023U)), (unsigned int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (-250.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(-250.000000f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.g) != ((int64_t)(116197824872555895LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=caller param=ret.g expected=%lld actual=%lld\n", (long long)((int64_t)(116197824872555895LL)), (long long)(r.g));
        exit(1);
    }
    g_abi_checks++;
    if ((r.h) != ((uint64_t)(642427886571154733ULL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_large_1 side=caller param=ret.h expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(642427886571154733ULL)), (unsigned long long)(r.h));
        exit(1);
    }
    }
    { SBf0 arg = (SBf0){ .a = 27U, .b = (-16), .c = (1), .d = 73800U, .tail = (int16_t)(19245) };
      SBf0 inout = arg;
      SBf0 r = abi_bitfield_0(arg, &inout, (int32_t)(175958273), -0.37500000);
    g_abi_checks++;
    if ((inout.a) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((-16))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((-16)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=caller param=inout_mut.c expected=%d actual=%d\n", (int)((1)), (int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != (524287U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=caller param=inout_mut.d expected=%u actual=%u\n", (unsigned int)(524287U), (unsigned int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.tail) != ((int16_t)(-1621))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=caller param=inout_mut.tail expected=%d actual=%d\n", (int)((int16_t)(-1621)), (int)(inout.tail));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (31U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(31U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((-8))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((-8)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((4095))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=caller param=ret.c expected=%d actual=%d\n", (int)((4095)), (int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (524287U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=caller param=ret.d expected=%u actual=%u\n", (unsigned int)(524287U), (unsigned int)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.tail) != ((int16_t)(-15414))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_0 side=caller param=ret.tail expected=%d actual=%d\n", (int)((int16_t)(-15414)), (int)(r.tail));
        exit(1);
    }
    }
    { SBf1 arg = (SBf1){ .a = 14U, .b = (-64), .c = 1U, .d = (-1024) };
      SBf1 inout = arg;
      SBf1 r = abi_bitfield_1(arg, &inout, (int32_t)(945738591), -443.70312500);
    g_abi_checks++;
    if ((inout.a) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((-1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (511U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(511U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != ((1023))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=caller param=inout_mut.d expected=%d actual=%d\n", (int)((1023)), (int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (31U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(31U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((-64))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=caller param=ret.b expected=%d actual=%d\n", (int)((-64)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((1023))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_1 side=caller param=ret.d expected=%d actual=%d\n", (int)((1023)), (int)(r.d));
        exit(1);
    }
    }
    { SBf2 arg = (SBf2){ .a = 0U, .b = (0), .c = 16383U, .d = 987.65625000 };
      SBf2 inout = arg;
      SBf2 r = abi_bitfield_2(arg, &inout, (int32_t)(-336702730), -855.51562500);
    g_abi_checks++;
    if ((inout.a) != (2047U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(2047U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((-1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != (-662.87500000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=caller param=inout_mut.d expected=%.8f actual=%.8f\n", (double)(-662.87500000), (double)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((-4096))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=caller param=ret.b expected=%d actual=%d\n", (int)((-4096)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (16383U)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(16383U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (-954.79687500)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_bitfield_2 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(-954.79687500), (double)(r.d));
        exit(1);
    }
    }
    { int64_t r = abi_deep_spill_all((int8_t)(-38), (uint8_t)(149U), (int16_t)(-13081), (uint16_t)(57369U), (int32_t)(241859261), (SSpillInt16){ .a = (int64_t)(-14752100505180356LL), .b = (uint64_t)(21755713673176755ULL) }, (uint32_t)(3153168723U), (int64_t)(288007615195899247LL), (uint64_t)(674976428394035378ULL), (_Bool)1, -169.187500f, 67.29687500, -157.375000f, 66.93750000, -88.375000f, 896.95312500, -14.875000f, (SSpillSse16){ .a = -163.15625000, .b = -903.67187500 }, 978.00000000, 81.000000f, -774.78125000, (SSpillMix16){ .i = (int32_t)(-41616084), .f = -173.687500f, .d = -767.42187500 }, (int32_t)(503319564), 246.17187500);
    g_abi_checks++;
    if ((r) != ((int64_t)(134918566053113884LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_all side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(134918566053113884LL)), (long long)(r));
        exit(1);
    }
    }
    { double r = abi_deep_spill_rand(-244.125000f, -124.000000f, (int8_t)(-78), 200.625000f, (SSpillInt16){ .a = (int64_t)(259903506776695107LL), .b = (uint64_t)(412548583373441872ULL) }, (int64_t)(-69288394036306621LL), (int32_t)(496014734), (int64_t)(208720732100521872LL), (int64_t)(121902441411674737LL), (uint16_t)(29996U), (int32_t)(-386403625), (SSpillSse16){ .a = -20.10937500, .b = -24.62500000 }, (uint16_t)(26534U), (uint8_t)(140U), (uint16_t)(17661U), -53.51562500, (SSpillInt16){ .a = (int64_t)(69186755409137701LL), .b = (uint64_t)(8711535533307703ULL) }, -708.00000000);
    g_abi_checks++;
    if ((r) != (341.93750000)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_deep_spill_rand side=caller param=ret expected=%.8f actual=%.8f\n", (double)(341.93750000), (double)(r));
        exit(1);
    }
    }
    { int64_t r = abi_variadic_mix("lsildddlididsidlddld", (int32_t)(276515096), 870.18750000, (int64_t)(125198521526195704LL), 286.95312500, (long long)(139271150653251020LL), "vstr_7003_1", (int)(253790330), (long long)(121669901333425794LL), 450.06250000, 36.21875000, 68.87500000, (long long)(251646443365583367LL), (int)(623637306), 767.51562500, (int)(257455121), 970.53125000, "vstr_7003_12", (int)(253102716), -841.37500000, (long long)(-230115331852158059LL), -39.75000000, 69.28125000, (long long)(-19498468216868244LL), -283.18750000);
    g_abi_checks++;
    if ((r) != ((int64_t)(-118102200812434038LL))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_variadic_mix side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(-118102200812434038LL)), (long long)(r));
        exit(1);
    }
    }
    { SCbMix r = abi_callback_dispatch(cb1_impl, cb2_impl, (int32_t)(490308950), -335.28125000);
    g_abi_checks++;
    if ((r.a) != (-177.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(-177.812500f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.i) != ((int32_t)(-721955506))) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=caller param=ret.i expected=%d actual=%d\n", (int)((int32_t)(-721955506)), (int)(r.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-183.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(-183.375000f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (-246.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=7003 func=abi_callback_dispatch side=caller param=ret.c expected=%.6f actual=%.6f\n", (double)(-246.937500f), (double)(r.c));
        exit(1);
    }
    }
    printf("ABI_OK seed=7003 checks=%d\n", g_abi_checks);
    return 0;
}
