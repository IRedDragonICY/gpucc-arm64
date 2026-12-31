/* Auto-generated ABI caller (seed=2004) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SLargeA r = abi_large_0((int64_t)(71394973246832718LL), (int32_t)(999066406), (SLargeB){ .a = (uint64_t)(978492318179451163ULL), .b = -661.06250000, .c = (int64_t)(105043766931679544LL), .d = 774.85937500, .e = (uint64_t)(289079891681284860ULL), .f = -212.32812500, .g = (int32_t)(26198103), .h = 181.187500f, .k = (int64_t)(-14341977863552889LL) }, (uint16_t)(54162U), 279.50000000, (int8_t)(65), (uint64_t)(295774313984266345ULL), (int32_t)(-882823122), -181.125000f, (int64_t)(273555656500949229LL), (SLargeA){ .a = -243.56250000, .b = 845.71875000, .c = 920.96875000 }, 323.64062500);
    g_abi_checks++;
    if ((r.a) != (925.50000000)) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_0 side=caller param=ret.a expected=%.8f actual=%.8f\n", (double)(925.50000000), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (313.85937500)) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_0 side=caller param=ret.b expected=%.8f actual=%.8f\n", (double)(313.85937500), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (928.68750000)) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_0 side=caller param=ret.c expected=%.8f actual=%.8f\n", (double)(928.68750000), (double)(r.c));
        exit(1);
    }
    }
    { SLargeB r = abi_large_1((int64_t)(212103189486016775LL), (int32_t)(-958601989), (SLargeA){ .a = 864.78125000, .b = -413.81250000, .c = -776.68750000 }, (uint16_t)(17099U), -758.71875000, (int8_t)(-6), (uint64_t)(489092537811099061ULL), (int32_t)(-355161072), -39.437500f, (int64_t)(-61820222696149747LL), (SLargeB){ .a = (uint64_t)(532142859731848241ULL), .b = 337.87500000, .c = (int64_t)(-8094632093305353LL), .d = -485.25000000, .e = (uint64_t)(650805333550980999ULL), .f = -944.48437500, .g = (int32_t)(-543600000), .h = -5.875000f, .k = (int64_t)(-200173362244214239LL) }, 381.70312500);
    g_abi_checks++;
    if ((r.a) != ((uint64_t)(887220955493449717ULL))) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_1 side=caller param=ret.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(887220955493449717ULL)), (unsigned long long)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-994.23437500)) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_1 side=caller param=ret.b expected=%.8f actual=%.8f\n", (double)(-994.23437500), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((int64_t)(62221112041852141LL))) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_1 side=caller param=ret.c expected=%lld actual=%lld\n", (long long)((int64_t)(62221112041852141LL)), (long long)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (453.04687500)) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_1 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(453.04687500), (double)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != ((uint64_t)(1143660060431307549ULL))) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_1 side=caller param=ret.e expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(1143660060431307549ULL)), (unsigned long long)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (-437.60937500)) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_1 side=caller param=ret.f expected=%.8f actual=%.8f\n", (double)(-437.60937500), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.g) != ((int32_t)(953903876))) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_1 side=caller param=ret.g expected=%d actual=%d\n", (int)((int32_t)(953903876)), (int)(r.g));
        exit(1);
    }
    g_abi_checks++;
    if ((r.h) != (-51.562500f)) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_1 side=caller param=ret.h expected=%.6f actual=%.6f\n", (double)(-51.562500f), (double)(r.h));
        exit(1);
    }
    g_abi_checks++;
    if ((r.k) != ((int64_t)(249499965877781653LL))) {
        fprintf(stderr, "ABI_FAIL seed=2004 func=abi_large_1 side=caller param=ret.k expected=%lld actual=%lld\n", (long long)((int64_t)(249499965877781653LL)), (long long)(r.k));
        exit(1);
    }
    }
    printf("ABI_OK seed=2004 checks=%d\n", g_abi_checks);
    return 0;
}
