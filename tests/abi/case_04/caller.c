/* Auto-generated ABI caller (seed=1004) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SInt r = abi_small_0((int32_t)(-227528344), (SInt){ .a = (int32_t)(-412933645), .b = (int16_t)(20778), .c = (uint8_t)(22U), .d = (_Bool)1 }, 133.48437500, (SSse){ .a = -224.750000f }, -117.437500f, (SMixA){ .x = (int16_t)(-20874), .y = (uint16_t)(17510U), .z = -6.437500f, .w = -46.437500f }, (int64_t)(-45293797144630347LL), (SMixB){ .a = 255.812500f, .b = 249.375000f, .q = (int64_t)(204795534146515216LL) });
    g_abi_checks++;
    if ((r.a) != ((int32_t)(921131301))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=caller param=ret.a expected=%d actual=%d\n", (int)((int32_t)(921131301)), (int)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != ((int16_t)(213))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=caller param=ret.b expected=%d actual=%d\n", (int)((int16_t)(213)), (int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != ((uint8_t)(36U))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=caller param=ret.c expected=%u actual=%u\n", (unsigned int)((uint8_t)(36U)), (unsigned int)(r.c));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != ((_Bool)0)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_0 side=caller param=ret.d expected=%d actual=%d\n", (int)((_Bool)0), (int)(r.d));
        exit(1);
    }
    }
    { SSse r = abi_small_1((int32_t)(-376210466), (SSse){ .a = 65.625000f }, 189.57812500, (SMixA){ .x = (int16_t)(17933), .y = (uint16_t)(20549U), .z = 50.437500f, .w = -111.500000f }, -194.625000f, (SMixB){ .a = -216.875000f, .b = 75.875000f, .q = (int64_t)(39039971866107149LL) }, (int64_t)(-172944384249371132LL), (SInt){ .a = (int32_t)(-271504990), .b = (int16_t)(24327), .c = (uint8_t)(8U), .d = (_Bool)1 });
    g_abi_checks++;
    if ((r.a) != (105.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_1 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(105.000000f), (double)(r.a));
        exit(1);
    }
    }
    { SMixA r = abi_small_2((int32_t)(-771830005), (SMixA){ .x = (int16_t)(18314), .y = (uint16_t)(39638U), .z = 49.500000f, .w = -169.937500f }, -617.81250000, (SMixB){ .a = -225.312500f, .b = -72.312500f, .q = (int64_t)(-5842181420545552LL) }, 209.562500f, (SInt){ .a = (int32_t)(-70578459), .b = (int16_t)(28880), .c = (uint8_t)(115U), .d = (_Bool)0 }, (int64_t)(-115351833800996568LL), (SSse){ .a = 75.437500f });
    g_abi_checks++;
    if ((r.x) != ((int16_t)(-236))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=caller param=ret.x expected=%d actual=%d\n", (int)((int16_t)(-236)), (int)(r.x));
        exit(1);
    }
    g_abi_checks++;
    if ((r.y) != ((uint16_t)(51465U))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=caller param=ret.y expected=%u actual=%u\n", (unsigned int)((uint16_t)(51465U)), (unsigned int)(r.y));
        exit(1);
    }
    g_abi_checks++;
    if ((r.z) != (-49.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=caller param=ret.z expected=%.6f actual=%.6f\n", (double)(-49.937500f), (double)(r.z));
        exit(1);
    }
    g_abi_checks++;
    if ((r.w) != (-86.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_2 side=caller param=ret.w expected=%.6f actual=%.6f\n", (double)(-86.937500f), (double)(r.w));
        exit(1);
    }
    }
    { SMixB r = abi_small_3((int32_t)(768889915), (SMixB){ .a = 244.250000f, .b = 95.312500f, .q = (int64_t)(-59122807701208618LL) }, -180.76562500, (SInt){ .a = (int32_t)(909342850), .b = (int16_t)(-15655), .c = (uint8_t)(4U), .d = (_Bool)1 }, -189.562500f, (SSse){ .a = 254.812500f }, (int64_t)(209490055088332783LL), (SMixA){ .x = (int16_t)(27030), .y = (uint16_t)(52911U), .z = -211.062500f, .w = 218.562500f });
    g_abi_checks++;
    if ((r.a) != (-131.125000f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(-131.125000f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (198.937500f)) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(198.937500f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.q) != ((int64_t)(137473885528816122LL))) {
        fprintf(stderr, "ABI_FAIL seed=1004 func=abi_small_3 side=caller param=ret.q expected=%lld actual=%lld\n", (long long)((int64_t)(137473885528816122LL)), (long long)(r.q));
        exit(1);
    }
    }
    printf("ABI_OK seed=1004 checks=%d\n", g_abi_checks);
    return 0;
}
