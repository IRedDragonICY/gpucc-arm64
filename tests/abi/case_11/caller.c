/* Auto-generated ABI caller (seed=2005) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SLargeA r = abi_large_0((int64_t)(-271585279454782855LL), (int32_t)(-104767781), (SLargeB){ .a = 666.82812500, .b = (int64_t)(235506942421543220LL), .c = -666.79687500, .d = (uint64_t)(620371991113852704ULL), .e = (int32_t)(-122418394), .f = 114.562500f }, (uint16_t)(25834U), 53.68750000, (int8_t)(-72), (uint64_t)(1054166029808227167ULL), (int32_t)(106702702), -146.375000f, (int64_t)(172366027682691957LL), (SLargeA){ .a = 760.01562500, .b = -401.46875000, .c = 141.25000000 }, 786.35937500);
    g_abi_checks++;
    if ((r.a) != (-23.06250000)) {
        fprintf(stderr, "ABI_FAIL seed=2005 func=abi_large_0 side=caller param=ret.a expected=%.8f actual=%.8f\n", (double)(-23.06250000), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (881.60937500)) {
        fprintf(stderr, "ABI_FAIL seed=2005 func=abi_large_0 side=caller param=ret.b expected=%.8f actual=%.8f\n", (double)(881.60937500), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (-339.17187500)) {
        fprintf(stderr, "ABI_FAIL seed=2005 func=abi_large_0 side=caller param=ret.c expected=%.8f actual=%.8f\n", (double)(-339.17187500), (double)(r.c));
        exit(1);
    }
    }
    { SLargeB r = abi_large_1((int64_t)(208853818466545940LL), (int32_t)(319814265), (SLargeA){ .a = -132.42187500, .b = 173.31250000, .c = -885.12500000 }, (uint16_t)(40737U), -1001.45312500, (int8_t)(-70), (uint64_t)(975615438668881713ULL), (int32_t)(683313595), 21.812500f, (int64_t)(62518772787367095LL), (SLargeB){ .a = -24.15625000, .b = (int64_t)(278571318687277126LL), .c = -386.73437500, .d = (uint64_t)(536719514471867642ULL), .e = (int32_t)(899409290), .f = 228.687500f }, -746.15625000);
    g_abi_checks++;
    if ((r.a) != (990.85937500)) {
        fprintf(stderr, "ABI_FAIL seed=2005 func=abi_large_1 side=caller param=ret.a expected=%.8f actual=%.8f\n", (double)(990.85937500), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((int64_t)(153529519997519044LL))) {
        fprintf(stderr, "ABI_FAIL seed=2005 func=abi_large_1 side=caller param=ret.b expected=%lld actual=%lld\n", (long long)((int64_t)(153529519997519044LL)), (long long)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (731.50000000)) {
        fprintf(stderr, "ABI_FAIL seed=2005 func=abi_large_1 side=caller param=ret.c expected=%.8f actual=%.8f\n", (double)(731.50000000), (double)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((uint64_t)(285896655981033643ULL))) {
        fprintf(stderr, "ABI_FAIL seed=2005 func=abi_large_1 side=caller param=ret.d expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(285896655981033643ULL)), (unsigned long long)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != ((int32_t)(-64208937))) {
        fprintf(stderr, "ABI_FAIL seed=2005 func=abi_large_1 side=caller param=ret.e expected=%d actual=%d\n", (int)((int32_t)(-64208937)), (int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (24.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=2005 func=abi_large_1 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(24.437500f), (double)(r.f));
        exit(1);
    }
    }
    printf("ABI_OK seed=2005 checks=%d\n", g_abi_checks);
    return 0;
}
