/* Auto-generated ABI caller (seed=7002) */
#include "abi_common.h"

int g_abi_checks = 0;

static SCbMix cb1_impl(int32_t a, SCbMix m, double d, SCbLarge l, float f) {
    g_abi_checks++;
    if ((a) != ((int32_t)(-881633887))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=a expected=%d actual=%d\n", (int)((int32_t)(-881633887)), (int)(a));
        exit(1);
    }
    g_abi_checks++;
    if ((m.b) != ((uint8_t)(164U))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=m.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(164U)), (unsigned int)(m.b));
        exit(1);
    }
    g_abi_checks++;
    if ((m.f) != (133.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=m.f expected=%.6f actual=%.6f\n", (double)(133.937500f), (double)(m.f));
        exit(1);
    }
    g_abi_checks++;
    if ((m.d) != (81.37500000)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=m.d expected=%.8f actual=%.8f\n", (double)(81.37500000), (double)(m.d));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (-496.25000000)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(-496.25000000), (double)(d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.a) != ((int64_t)(-142544953415451517LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=l.a expected=%lld actual=%lld\n", (long long)((int64_t)(-142544953415451517LL)), (long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (-172.26562500)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(-172.26562500), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((uint32_t)(1166425463U))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=l.c expected=%u actual=%u\n", (unsigned int)((uint32_t)(1166425463U)), (unsigned int)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((l.d) != (67.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=l.d expected=%.6f actual=%.6f\n", (double)(67.437500f), (double)(l.d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.e) != ((int16_t)(28464))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=l.e expected=%d actual=%d\n", (int)((int16_t)(28464)), (int)(l.e));
        exit(1);
    }
    g_abi_checks++;
    if ((l.f) != ((int64_t)(199627628738866200LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=l.f expected=%lld actual=%lld\n", (long long)((int64_t)(199627628738866200LL)), (long long)(l.f));
        exit(1);
    }
    g_abi_checks++;
    if ((f) != (65.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb1_impl side=caller_cb param=f expected=%.6f actual=%.6f\n", (double)(65.812500f), (double)(f));
        exit(1);
    }
    return (SCbMix){ .b = (uint8_t)(167U), .f = 227.062500f, .d = -588.35937500 };
}

static SCbLarge cb2_impl(SCbLarge l, int64_t k, SCbMix m, double d) {
    g_abi_checks++;
    if ((l.a) != ((int64_t)(127917211629084588LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb2_impl side=caller_cb param=l.a expected=%lld actual=%lld\n", (long long)((int64_t)(127917211629084588LL)), (long long)(l.a));
        exit(1);
    }
    g_abi_checks++;
    if ((l.b) != (-359.07812500)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb2_impl side=caller_cb param=l.b expected=%.8f actual=%.8f\n", (double)(-359.07812500), (double)(l.b));
        exit(1);
    }
    g_abi_checks++;
    if ((l.c) != ((uint32_t)(2353897135U))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb2_impl side=caller_cb param=l.c expected=%u actual=%u\n", (unsigned int)((uint32_t)(2353897135U)), (unsigned int)(l.c));
        exit(1);
    }
    g_abi_checks++;
    if ((l.d) != (-84.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb2_impl side=caller_cb param=l.d expected=%.6f actual=%.6f\n", (double)(-84.937500f), (double)(l.d));
        exit(1);
    }
    g_abi_checks++;
    if ((l.e) != ((int16_t)(-8987))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb2_impl side=caller_cb param=l.e expected=%d actual=%d\n", (int)((int16_t)(-8987)), (int)(l.e));
        exit(1);
    }
    g_abi_checks++;
    if ((l.f) != ((int64_t)(-259115169837719540LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb2_impl side=caller_cb param=l.f expected=%lld actual=%lld\n", (long long)((int64_t)(-259115169837719540LL)), (long long)(l.f));
        exit(1);
    }
    g_abi_checks++;
    if ((k) != ((int64_t)(223628733277123565LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb2_impl side=caller_cb param=k expected=%lld actual=%lld\n", (long long)((int64_t)(223628733277123565LL)), (long long)(k));
        exit(1);
    }
    g_abi_checks++;
    if ((m.b) != ((uint8_t)(206U))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb2_impl side=caller_cb param=m.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(206U)), (unsigned int)(m.b));
        exit(1);
    }
    g_abi_checks++;
    if ((m.f) != (53.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb2_impl side=caller_cb param=m.f expected=%.6f actual=%.6f\n", (double)(53.875000f), (double)(m.f));
        exit(1);
    }
    g_abi_checks++;
    if ((m.d) != (441.51562500)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb2_impl side=caller_cb param=m.d expected=%.8f actual=%.8f\n", (double)(441.51562500), (double)(m.d));
        exit(1);
    }
    g_abi_checks++;
    if ((d) != (122.57812500)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=cb2_impl side=caller_cb param=d expected=%.8f actual=%.8f\n", (double)(122.57812500), (double)(d));
        exit(1);
    }
    return (SCbLarge){ .a = (int64_t)(-121326410060766238LL), .b = -980.51562500, .c = (uint32_t)(2738902065U), .d = -252.312500f, .e = (int16_t)(489), .f = (int64_t)(-263867411716642954LL) };
}

int main(void) {
    { SInt r = abi_small_0((int32_t)(-927505201), (SInt){ .a = (int8_t)(-6), .b = (int32_t)(-702113214), .c = (int16_t)(-27585), .d = (int64_t)(-277044125638381332LL) }, 104.48437500, (SSse){ .a = -216.250000f, .b = 223.750000f, .c = 123.062500f, .d = 69.437500f }, -82.625000f, (SMixA){ .a = -39.562500f, .b = 152.500000f, .q = (int64_t)(242488616505673612LL) }, (int64_t)(-173630728674682558LL), (SMixB){ .b = (uint8_t)(118U), .f = 51.000000f, .d = -778.67187500 });
    g_abi_checks++;
    if ((r.a) != ((int8_t)(-42))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_0 side=caller param=ret.a expected=%d actual=%d\n", (int)((int8_t)(-42)), (int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((int32_t)(-377757188))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((int32_t)(-377757188)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((int16_t)(-9375))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_0 side=caller param=ret.c expected=%d actual=%d\n", (int)((int16_t)(-9375)), (int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((int64_t)(-175840859404302171LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_0 side=caller param=ret.d expected=%lld actual=%lld\n", (long long)((int64_t)(-175840859404302171LL)), (long long)(r.d));
        exit(1);
    }
    }
    { SSse r = abi_small_1((int32_t)(903873579), (SSse){ .a = 199.500000f, .b = -198.125000f, .c = -162.625000f, .d = 119.750000f }, 373.75000000, (SMixA){ .a = 250.625000f, .b = 100.625000f, .q = (int64_t)(85486463525216790LL) }, -171.500000f, (SMixB){ .b = (uint8_t)(52U), .f = 91.187500f, .d = 105.20312500 }, (int64_t)(11946125212558668LL), (SInt){ .a = (int8_t)(40), .b = (int32_t)(-515588149), .c = (int16_t)(10568), .d = (int64_t)(46550820534965623LL) });
    g_abi_checks++;
    if ((r.a) != (-15.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_1 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(-15.000000f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (71.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_1 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(71.187500f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (248.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_1 side=caller param=ret.c expected=%.6f actual=%.6f\n", (double)(248.937500f), (double)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (205.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_1 side=caller param=ret.d expected=%.6f actual=%.6f\n", (double)(205.562500f), (double)(r.d));
        exit(1);
    }
    }
    { SMixA r = abi_small_2((int32_t)(234174750), (SMixA){ .a = -220.187500f, .b = 25.125000f, .q = (int64_t)(224873443262634042LL) }, 191.64062500, (SMixB){ .b = (uint8_t)(174U), .f = 2.625000f, .d = -965.82812500 }, 23.187500f, (SInt){ .a = (int8_t)(-90), .b = (int32_t)(238107894), .c = (int16_t)(21131), .d = (int64_t)(-90790958056632557LL) }, (int64_t)(20484043184699965LL), (SSse){ .a = 203.375000f, .b = 174.125000f, .c = 148.750000f, .d = -99.187500f });
    g_abi_checks++;
    if ((r.a) != (-106.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_2 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(-106.000000f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-52.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_2 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(-52.562500f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.q) != ((int64_t)(280092234498222832LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_2 side=caller param=ret.q expected=%lld actual=%lld\n", (long long)((int64_t)(280092234498222832LL)), (long long)(r.q));
        exit(1);
    }
    }
    { SMixB r = abi_small_3((int32_t)(-602419019), (SMixB){ .b = (uint8_t)(210U), .f = -184.125000f, .d = -363.26562500 }, 360.01562500, (SInt){ .a = (int8_t)(-46), .b = (int32_t)(808651161), .c = (int16_t)(24544), .d = (int64_t)(-232928177339827730LL) }, -221.187500f, (SSse){ .a = -81.125000f, .b = 214.187500f, .c = 116.937500f, .d = -59.625000f }, (int64_t)(-270984264217935539LL), (SMixA){ .a = -72.000000f, .b = -198.500000f, .q = (int64_t)(212477399456916778LL) });
    g_abi_checks++;
    if ((r.b) != ((uint8_t)(91U))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_3 side=caller param=ret.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(91U)), (unsigned int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (190.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_3 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(190.062500f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (504.50000000)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_small_3 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(504.50000000), (double)(r.d));
        exit(1);
    }
    }
    { SLargeA r = abi_large_0((int64_t)(78126091074778816LL), (int32_t)(8516929), (SLargeB){ .a = (int64_t)(37733964557241863LL), .b = -12.18750000, .c = (uint32_t)(2628292036U), .d = 170.187500f, .e = (int16_t)(-11965), .f = (int64_t)(-22726829290139701LL) }, (uint16_t)(10789U), -556.79687500, (int8_t)(114), (uint64_t)(731399831137402642ULL), (int32_t)(-30263692), 124.312500f, (int64_t)(-124748121151600109LL), (SLargeA){ .a = (int64_t)(-35786302983360863LL), .b = -363.04687500, .c = (int32_t)(658359327), .d = -150.125000f }, -460.15625000);
    g_abi_checks++;
    if ((r.a) != ((int64_t)(217101423728944191LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_large_0 side=caller param=ret.a expected=%lld actual=%lld\n", (long long)((int64_t)(217101423728944191LL)), (long long)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-92.78125000)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_large_0 side=caller param=ret.b expected=%.8f actual=%.8f\n", (double)(-92.78125000), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((int32_t)(-964592219))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_large_0 side=caller param=ret.c expected=%d actual=%d\n", (int)((int32_t)(-964592219)), (int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (-9.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_large_0 side=caller param=ret.d expected=%.6f actual=%.6f\n", (double)(-9.000000f), (double)(r.d));
        exit(1);
    }
    }
    { SLargeB r = abi_large_1((int64_t)(-85711632039352224LL), (int32_t)(451009223), (SLargeA){ .a = (int64_t)(-39704918717468603LL), .b = -683.18750000, .c = (int32_t)(-844654910), .d = 24.812500f }, (uint16_t)(27391U), 22.04687500, (int8_t)(-103), (uint64_t)(14668100495230683ULL), (int32_t)(-680564123), -49.625000f, (int64_t)(-222769146204367701LL), (SLargeB){ .a = (int64_t)(284712872092118768LL), .b = 681.32812500, .c = (uint32_t)(904481996U), .d = 18.375000f, .e = (int16_t)(9784), .f = (int64_t)(113080521531891083LL) }, -744.53125000);
    g_abi_checks++;
    if ((r.a) != ((int64_t)(267189169630264070LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_large_1 side=caller param=ret.a expected=%lld actual=%lld\n", (long long)((int64_t)(267189169630264070LL)), (long long)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-130.04687500)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_large_1 side=caller param=ret.b expected=%.8f actual=%.8f\n", (double)(-130.04687500), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((uint32_t)(2246490545U))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_large_1 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)((uint32_t)(2246490545U)), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (41.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_large_1 side=caller param=ret.d expected=%.6f actual=%.6f\n", (double)(41.187500f), (double)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != ((int16_t)(10867))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_large_1 side=caller param=ret.e expected=%d actual=%d\n", (int)((int16_t)(10867)), (int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != ((int64_t)(157228230049921161LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_large_1 side=caller param=ret.f expected=%lld actual=%lld\n", (long long)((int64_t)(157228230049921161LL)), (long long)(r.f));
        exit(1);
    }
    }
    { SBf0 arg = (SBf0){ .a = 116U, .b = (-54), .c = 1U, .d = (-11039799), .e = 303776936U, .x = 664.20312500, .y = (int64_t)(-107982476773104462LL) };
      SBf0 inout = arg;
      SBf0 r = abi_bitfield_0(arg, &inout, (int32_t)(-557911381), -305.53125000);
    g_abi_checks++;
    if ((inout.a) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((-1)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=inout_mut.d expected=%d actual=%d\n", (int)((1)), (int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.e) != (228701347U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=inout_mut.e expected=%u actual=%u\n", (unsigned int)(228701347U), (unsigned int)(inout.e));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.x) != (-481.96875000)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=inout_mut.x expected=%.8f actual=%.8f\n", (double)(-481.96875000), (double)(inout.x));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.y) != ((int64_t)(32763330549920859LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=inout_mut.y expected=%lld actual=%lld\n", (long long)((int64_t)(32763330549920859LL)), (long long)(inout.y));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (63U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(63U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((0))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((0)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=ret.d expected=%d actual=%d\n", (int)((-1)), (int)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != (527905554U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=ret.e expected=%u actual=%u\n", (unsigned int)(527905554U), (unsigned int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.x) != (370.04687500)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=ret.x expected=%.8f actual=%.8f\n", (double)(370.04687500), (double)(r.x));
        exit(1);
    }
    g_abi_checks++;
    if ((r.y) != ((int64_t)(159757297992480952LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_0 side=caller param=ret.y expected=%lld actual=%lld\n", (long long)((int64_t)(159757297992480952LL)), (long long)(r.y));
        exit(1);
    }
    }
    { SBf1 arg = (SBf1){ .a = 1U, .b = (-1), .c = 1U, .d = (1) };
      SBf1 inout = arg;
      SBf1 r = abi_bitfield_1(arg, &inout, (int32_t)(645505389), 631.06250000);
    g_abi_checks++;
    if ((inout.a) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_1 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((-64))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_1 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((-64)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_1 side=caller param=inout_mut.c expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != ((-1024))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_1 side=caller param=inout_mut.d expected=%d actual=%d\n", (int)((-1024)), (int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_1 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_1 side=caller param=ret.b expected=%d actual=%d\n", (int)((1)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_1 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((1))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_1 side=caller param=ret.d expected=%d actual=%d\n", (int)((1)), (int)(r.d));
        exit(1);
    }
    }
    { SBf2 arg = (SBf2){ .a = 0U, .b = (-1), .c = (-4096), .d = 0U, .tail = (int16_t)(-20146) };
      SBf2 inout = arg;
      SBf2 r = abi_bitfield_2(arg, &inout, (int32_t)(-415923858), 506.79687500);
    g_abi_checks++;
    if ((inout.a) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_2 side=caller param=inout_mut.a expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(inout.a));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.b) != ((15))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_2 side=caller param=inout_mut.b expected=%d actual=%d\n", (int)((15)), (int)(inout.b));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.c) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_2 side=caller param=inout_mut.c expected=%d actual=%d\n", (int)((-1)), (int)(inout.c));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.d) != (225100U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_2 side=caller param=inout_mut.d expected=%u actual=%u\n", (unsigned int)(225100U), (unsigned int)(inout.d));
        exit(1);
    }
    g_abi_checks++;
    if ((inout.tail) != ((int16_t)(8049))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_2 side=caller param=inout_mut.tail expected=%d actual=%d\n", (int)((int16_t)(8049)), (int)(inout.tail));
        exit(1);
    }
    g_abi_checks++;
    if ((r.a) != (1U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_2 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)(1U), (unsigned int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((-1))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_2 side=caller param=ret.b expected=%d actual=%d\n", (int)((-1)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((-1109))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_2 side=caller param=ret.c expected=%d actual=%d\n", (int)((-1109)), (int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (0U)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_2 side=caller param=ret.d expected=%u actual=%u\n", (unsigned int)(0U), (unsigned int)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.tail) != ((int16_t)(-10272))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_bitfield_2 side=caller param=ret.tail expected=%d actual=%d\n", (int)((int16_t)(-10272)), (int)(r.tail));
        exit(1);
    }
    }
    { int64_t r = abi_deep_spill_all((int8_t)(108), (uint8_t)(207U), (int16_t)(-27112), (uint16_t)(10219U), (int32_t)(-192842462), (SSpillInt16){ .a = (int64_t)(164360590978256449LL), .b = (uint64_t)(634873774971031804ULL) }, (uint32_t)(2198799286U), (int64_t)(-260911092725839193LL), (uint64_t)(1147170641104507801ULL), (_Bool)0, -206.437500f, -760.67187500, -11.500000f, -657.37500000, 66.000000f, -561.84375000, 92.187500f, (SSpillSse16){ .a = 618.93750000, .b = -213.57812500 }, -104.06250000, -163.125000f, -868.90625000, (SSpillMix16){ .d = -596.93750000, .i = (int32_t)(-612642856), .f = 244.750000f }, (int32_t)(-868227999), 188.75000000);
    g_abi_checks++;
    if ((r) != ((int64_t)(192112171664992332LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_deep_spill_all side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(192112171664992332LL)), (long long)(r));
        exit(1);
    }
    }
    { double r = abi_deep_spill_rand((int64_t)(-18946598686523351LL), -174.812500f, (_Bool)0, (int32_t)(-235932067), (SSpillSse16){ .a = 571.03125000, .b = 611.32812500 }, (uint32_t)(2099886399U), (int16_t)(17476), (uint16_t)(47657U), (uint32_t)(1599512532U), (int32_t)(-814020096), (_Bool)0, (SSpillMix16){ .d = 642.31250000, .i = (int32_t)(395494075), .f = 115.437500f }, (_Bool)0, (uint64_t)(295082325807660894ULL), (uint32_t)(2253936923U), -209.875000f, (SSpillMix16){ .d = -944.23437500, .i = (int32_t)(913555968), .f = 157.750000f }, (uint8_t)(168U));
    g_abi_checks++;
    if ((r) != (-756.71875000)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_deep_spill_rand side=caller param=ret expected=%.8f actual=%.8f\n", (double)(-756.71875000), (double)(r));
        exit(1);
    }
    }
    { int64_t r = abi_variadic_mix("iildddildsldddsidlld", (int32_t)(-267374654), 452.56250000, (int64_t)(54375067710611614LL), -982.40625000, (int)(-831925243), (int)(666728409), (long long)(102853725556379921LL), -102.09375000, 228.78125000, 221.35937500, (int)(969710167), (long long)(-7493746161660200LL), -706.51562500, "vstr_7002_9", (long long)(-38428174161028552LL), 441.28125000, 635.53125000, -428.42187500, "vstr_7002_14", (int)(-667786927), -793.98437500, (long long)(189021056597338600LL), (long long)(-212390871900345627LL), -578.56250000);
    g_abi_checks++;
    if ((r) != ((int64_t)(38842033904371957LL))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_variadic_mix side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(38842033904371957LL)), (long long)(r));
        exit(1);
    }
    }
    { SCbMix r = abi_callback_dispatch(cb1_impl, cb2_impl, (int32_t)(702600705), 181.57812500);
    g_abi_checks++;
    if ((r.b) != ((uint8_t)(212U))) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_callback_dispatch side=caller param=ret.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(212U)), (unsigned int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (74.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_callback_dispatch side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(74.375000f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (41.82812500)) {
        fprintf(stderr, "ABI_FAIL seed=7002 func=abi_callback_dispatch side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(41.82812500), (double)(r.d));
        exit(1);
    }
    }
    printf("ABI_OK seed=7002 checks=%d\n", g_abi_checks);
    return 0;
}
