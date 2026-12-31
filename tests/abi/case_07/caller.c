/* Auto-generated ABI caller (seed=2001) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SLargeA r = abi_large_0((int64_t)(33680156940113397LL), (int32_t)(562950689), (SLargeB){ .a = -513.92187500, .b = (int64_t)(-285859187153464615LL), .c = -810.28125000, .d = (uint64_t)(1091296504245043215ULL), .e = (int32_t)(168243434), .f = 183.312500f }, (uint16_t)(35108U), -952.54687500, (int8_t)(11), (uint64_t)(409323353063322774ULL), (int32_t)(-186169816), -112.437500f, (int64_t)(179952588088534565LL), (SLargeA){ .a = -1016.20312500, .b = -63.92187500, .c = 82.28125000 }, -633.15625000);
    g_abi_checks++;
    if ((r.a) != (-578.09375000)) {
        fprintf(stderr, "ABI_FAIL seed=2001 func=abi_large_0 side=caller param=ret.a expected=%.8f actual=%.8f\n", (double)(-578.09375000), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (259.62500000)) {
        fprintf(stderr, "ABI_FAIL seed=2001 func=abi_large_0 side=caller param=ret.b expected=%.8f actual=%.8f\n", (double)(259.62500000), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (11.29687500)) {
        fprintf(stderr, "ABI_FAIL seed=2001 func=abi_large_0 side=caller param=ret.c expected=%.8f actual=%.8f\n", (double)(11.29687500), (double)(r.c));
        exit(1);
    }
    }
    { SLargeB r = abi_large_1((int64_t)(-97374218608146194LL), (int32_t)(36212153), (SLargeA){ .a = -259.32812500, .b = 76.23437500, .c = -927.14062500 }, (uint16_t)(42234U), -845.42187500, (int8_t)(-64), (uint64_t)(41552045487408216ULL), (int32_t)(871464980), 245.562500f, (int64_t)(-267035744374747968LL), (SLargeB){ .a = -125.68750000, .b = (int64_t)(170396696780894787LL), .c = 721.42187500, .d = (uint64_t)(483134867358687592ULL), .e = (int32_t)(-91688842), .f = 161.812500f }, 330.23437500);
    g_abi_checks++;
    if ((r.a) != (398.59375000)) {
        fprintf(stderr, "ABI_FAIL seed=2001 func=abi_large_1 side=caller param=ret.a expected=%.8f actual=%.8f\n", (double)(398.59375000), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((int64_t)(57688707098524476LL))) {
        fprintf(stderr, "ABI_FAIL seed=2001 func=abi_large_1 side=caller param=ret.b expected=%lld actual=%lld\n", (long long)((int64_t)(57688707098524476LL)), (long long)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (-519.43750000)) {
        fprintf(stderr, "ABI_FAIL seed=2001 func=abi_large_1 side=caller param=ret.c expected=%.8f actual=%.8f\n", (double)(-519.43750000), (double)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((uint64_t)(554945526530549140ULL))) {
        fprintf(stderr, "ABI_FAIL seed=2001 func=abi_large_1 side=caller param=ret.d expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(554945526530549140ULL)), (unsigned long long)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != ((int32_t)(197607158))) {
        fprintf(stderr, "ABI_FAIL seed=2001 func=abi_large_1 side=caller param=ret.e expected=%d actual=%d\n", (int)((int32_t)(197607158)), (int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (-196.437500f)) {
        fprintf(stderr, "ABI_FAIL seed=2001 func=abi_large_1 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(-196.437500f), (double)(r.f));
        exit(1);
    }
    }
    printf("ABI_OK seed=2001 checks=%d\n", g_abi_checks);
    return 0;
}
