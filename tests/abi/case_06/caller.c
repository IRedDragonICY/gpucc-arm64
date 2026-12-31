/* Auto-generated ABI caller (seed=1006) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SInt r = abi_small_0((int32_t)(-681010056), (SInt){ .a = (int64_t)(-249547036278992704LL), .b = (uint64_t)(283527306700207257ULL) }, 722.34375000, (SSse){ .a = 178.312500f, .b = -124.437500f, .c = -303.45312500 }, -48.000000f, (SMixA){ .i = (int32_t)(-96451969), .f = -131.250000f, .d = 401.75000000 }, (int64_t)(-212903767560418216LL), (SMixB){ .b = (uint8_t)(113U), .f = 222.000000f, .d = -572.54687500 });
    g_abi_checks++;
    if ((r.a) != ((int64_t)(-53330665468110890LL))) {
        fprintf(stderr, "ABI_FAIL seed=1006 func=abi_small_0 side=caller param=ret.a expected=%lld actual=%lld\n", (long long)((int64_t)(-53330665468110890LL)), (long long)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((uint64_t)(923793056636073498ULL))) {
        fprintf(stderr, "ABI_FAIL seed=1006 func=abi_small_0 side=caller param=ret.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(923793056636073498ULL)), (unsigned long long)(r.b));
        exit(1);
    }
    }
    { SSse r = abi_small_1((int32_t)(-86224054), (SSse){ .a = 172.625000f, .b = 27.312500f, .c = -596.31250000 }, -489.78125000, (SMixA){ .i = (int32_t)(85880914), .f = -242.000000f, .d = 907.50000000 }, -114.625000f, (SMixB){ .b = (uint8_t)(102U), .f = -97.437500f, .d = 899.93750000 }, (int64_t)(-280157597406970715LL), (SInt){ .a = (int64_t)(-244522215336412522LL), .b = (uint64_t)(52370726026542879ULL) });
    g_abi_checks++;
    if ((r.a) != (180.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1006 func=abi_small_1 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(180.500000f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-74.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=1006 func=abi_small_1 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(-74.000000f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (-101.20312500)) {
        fprintf(stderr, "ABI_FAIL seed=1006 func=abi_small_1 side=caller param=ret.c expected=%.8f actual=%.8f\n", (double)(-101.20312500), (double)(r.c));
        exit(1);
    }
    }
    { SMixA r = abi_small_2((int32_t)(-337917787), (SMixA){ .i = (int32_t)(-364908669), .f = 188.937500f, .d = 52.98437500 }, 480.87500000, (SMixB){ .b = (uint8_t)(102U), .f = 163.750000f, .d = 914.71875000 }, -249.187500f, (SInt){ .a = (int64_t)(-137637279138320542LL), .b = (uint64_t)(1006018503493645730ULL) }, (int64_t)(190365058664381893LL), (SSse){ .a = -29.375000f, .b = 153.437500f, .c = -661.85937500 });
    g_abi_checks++;
    if ((r.i) != ((int32_t)(279466704))) {
        fprintf(stderr, "ABI_FAIL seed=1006 func=abi_small_2 side=caller param=ret.i expected=%d actual=%d\n", (int)((int32_t)(279466704)), (int)(r.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (-176.187500f)) {
        fprintf(stderr, "ABI_FAIL seed=1006 func=abi_small_2 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(-176.187500f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (781.01562500)) {
        fprintf(stderr, "ABI_FAIL seed=1006 func=abi_small_2 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(781.01562500), (double)(r.d));
        exit(1);
    }
    }
    { SMixB r = abi_small_3((int32_t)(526672074), (SMixB){ .b = (uint8_t)(103U), .f = -33.250000f, .d = -491.23437500 }, -875.18750000, (SInt){ .a = (int64_t)(-54656038303993298LL), .b = (uint64_t)(362367198911118445ULL) }, 7.437500f, (SSse){ .a = 245.375000f, .b = -37.750000f, .c = 982.60937500 }, (int64_t)(-159358504847691466LL), (SMixA){ .i = (int32_t)(-79416055), .f = -240.250000f, .d = -53.07812500 });
    g_abi_checks++;
    if ((r.b) != ((uint8_t)(6U))) {
        fprintf(stderr, "ABI_FAIL seed=1006 func=abi_small_3 side=caller param=ret.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(6U)), (unsigned int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (161.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=1006 func=abi_small_3 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(161.375000f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (-916.21875000)) {
        fprintf(stderr, "ABI_FAIL seed=1006 func=abi_small_3 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(-916.21875000), (double)(r.d));
        exit(1);
    }
    }
    printf("ABI_OK seed=1006 checks=%d\n", g_abi_checks);
    return 0;
}
