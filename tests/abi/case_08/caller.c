/* Auto-generated ABI caller (seed=2002) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SLargeA r = abi_large_0((int64_t)(29195163621359844LL), (int32_t)(-531270627), (SLargeB){ .a = (int64_t)(113733940995061502LL), .b = -22.28125000, .c = (uint32_t)(1107534175U), .d = -149.000000f, .e = (int16_t)(-680), .f = (int64_t)(231377077070556299LL) }, (uint16_t)(53188U), -668.45312500, (int8_t)(99), (uint64_t)(315690482459954609ULL), (int32_t)(-594443936), 58.187500f, (int64_t)(233281140463304371LL), (SLargeA){ .a = (uint64_t)(182033808136236547ULL), .b = (uint64_t)(854664465480099775ULL), .c = (uint8_t)(190U) }, 780.84375000);
    g_abi_checks++;
    if ((r.a) != ((uint64_t)(293545102515326648ULL))) {
        fprintf(stderr, "ABI_FAIL seed=2002 func=abi_large_0 side=caller param=ret.a expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(293545102515326648ULL)), (unsigned long long)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((uint64_t)(807206516850687588ULL))) {
        fprintf(stderr, "ABI_FAIL seed=2002 func=abi_large_0 side=caller param=ret.b expected=%llu actual=%llu\n", (unsigned long long)((uint64_t)(807206516850687588ULL)), (unsigned long long)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((uint8_t)(91U))) {
        fprintf(stderr, "ABI_FAIL seed=2002 func=abi_large_0 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(91U)), (unsigned int)(r.c));
        exit(1);
    }
    }
    { SLargeB r = abi_large_1((int64_t)(85372596806499661LL), (int32_t)(872367643), (SLargeA){ .a = (uint64_t)(821606121581531170ULL), .b = (uint64_t)(328650354336618457ULL), .c = (uint8_t)(203U) }, (uint16_t)(27439U), -904.68750000, (int8_t)(-16), (uint64_t)(1070193603756342813ULL), (int32_t)(409086726), 144.687500f, (int64_t)(-85646079031576058LL), (SLargeB){ .a = (int64_t)(-187768229912348166LL), .b = -593.70312500, .c = (uint32_t)(880938625U), .d = 209.750000f, .e = (int16_t)(10448), .f = (int64_t)(-47658331152568497LL) }, 271.34375000);
    g_abi_checks++;
    if ((r.a) != ((int64_t)(-204140467125324774LL))) {
        fprintf(stderr, "ABI_FAIL seed=2002 func=abi_large_1 side=caller param=ret.a expected=%lld actual=%lld\n", (long long)((int64_t)(-204140467125324774LL)), (long long)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (627.20312500)) {
        fprintf(stderr, "ABI_FAIL seed=2002 func=abi_large_1 side=caller param=ret.b expected=%.8f actual=%.8f\n", (double)(627.20312500), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((uint32_t)(3061117692U))) {
        fprintf(stderr, "ABI_FAIL seed=2002 func=abi_large_1 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)((uint32_t)(3061117692U)), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (11.250000f)) {
        fprintf(stderr, "ABI_FAIL seed=2002 func=abi_large_1 side=caller param=ret.d expected=%.6f actual=%.6f\n", (double)(11.250000f), (double)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.e) != ((int16_t)(28544))) {
        fprintf(stderr, "ABI_FAIL seed=2002 func=abi_large_1 side=caller param=ret.e expected=%d actual=%d\n", (int)((int16_t)(28544)), (int)(r.e));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != ((int64_t)(-58374434735753630LL))) {
        fprintf(stderr, "ABI_FAIL seed=2002 func=abi_large_1 side=caller param=ret.f expected=%lld actual=%lld\n", (long long)((int64_t)(-58374434735753630LL)), (long long)(r.f));
        exit(1);
    }
    }
    printf("ABI_OK seed=2002 checks=%d\n", g_abi_checks);
    return 0;
}
