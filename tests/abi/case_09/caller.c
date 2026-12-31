/* Auto-generated ABI caller (seed=2003) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SLargeA r = abi_large_0((int64_t)(-205198718400497530LL), (int32_t)(-629222624), (SLargeB){ .a = (int64_t)(30043217180528496LL), .b = 602.73437500, .c = (int64_t)(-243409074416931355LL), .d = 744.35937500, .e = (uint32_t)(3938616391U), .f = 176.062500f, .g = (int64_t)(106238584544907239LL), .h = (uint64_t)(702683806448422734ULL) }, (uint16_t)(20072U), -253.48437500, (int8_t)(19), (uint64_t)(693264019316975595ULL), (int32_t)(-327309674), 228.812500f, (int64_t)(45099002437146693LL), (SLargeA){ .a = -28.562500f, .b = -86.875000f, .c = -174.437500f, .d = 22.250000f, .e = 111.937500f }, -770.85937500);
    g_abi_checks++;
    if ((r.a) != (91.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_0 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(91.312500f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (243.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_0 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(243.562500f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (18.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_0 side=caller param=ret.c expected=%.6f actual=%.6f\n", (double)(18.375000f), (double)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (193.875000f)) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_0 side=caller param=ret.d expected=%.6f actual=%.6f\n", (double)(193.875000f), (double)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != (-243.812500f)) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_0 side=caller param=ret.e expected=%.6f actual=%.6f\n", (double)(-243.812500f), (double)(r.e));
        exit(1);
    }
    }
    { SLargeB r = abi_large_1((int64_t)(135521798950563237LL), (int32_t)(-702780986), (SLargeA){ .a = -164.937500f, .b = -81.312500f, .c = 49.937500f, .d = 32.125000f, .e = 27.500000f }, (uint16_t)(34920U), -781.50000000, (int8_t)(-110), (uint64_t)(850580903856769044ULL), (int32_t)(-415734769), 236.875000f, (int64_t)(-19971621487207462LL), (SLargeB){ .a = (int64_t)(-186526865205481182LL), .b = -676.59375000, .c = (int64_t)(-194748996357133193LL), .d = 1004.48437500, .e = (uint32_t)(3532481164U), .f = -60.875000f, .g = (int64_t)(-4870442887985004LL), .h = (uint64_t)(118815078147885454ULL) }, 203.06250000);
    g_abi_checks++;
    if ((r.a) != ((int64_t)(-110960259924715446LL))) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_1 side=caller param=ret.a expected=%lld actual=%lld\n", (long long)((int64_t)(-110960259924715446LL)), (long long)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-155.40625000)) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_1 side=caller param=ret.b expected=%.8f actual=%.8f\n", (double)(-155.40625000), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((int64_t)(88236430515877386LL))) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_1 side=caller param=ret.c expected=%lld actual=%lld\n", (long long)((int64_t)(88236430515877386LL)), (long long)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (-324.73437500)) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_1 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(-324.73437500), (double)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != ((uint32_t)(524878712U))) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_1 side=caller param=ret.e expected=%u actual=%u\n", (unsigned int)((uint32_t)(524878712U)), (unsigned int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (102.312500f)) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_1 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(102.312500f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.g) != ((int64_t)(-230657841451136234LL))) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_1 side=caller param=ret.g expected=%lld actual=%lld\n", (long long)((int64_t)(-230657841451136234LL)), (long long)(r.g));
        exit(1);
    }
    g_abi_checks++;
    if ((r.h) != ((uint64_t)(565551652310042163ULL))) {
        fprintf(stderr, "ABI_FAIL seed=2003 func=abi_large_1 side=caller param=ret.h expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(565551652310042163ULL)), (unsigned long long)(r.h));
        exit(1);
    }
    }
    printf("ABI_OK seed=2003 checks=%d\n", g_abi_checks);
    return 0;
}
