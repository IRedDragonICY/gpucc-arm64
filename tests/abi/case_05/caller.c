/* Auto-generated ABI caller (seed=1005) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { SInt r = abi_small_0((int32_t)(905500949), (SInt){ .a = (uint8_t)(54U) }, 889.35937500, (SSse){ .a = 82.812500f, .b = -238.250000f, .c = -158.46875000 }, 173.187500f, (SMixA){ .b = (uint8_t)(195U), .f = 242.375000f, .d = -291.35937500 }, (int64_t)(-147579497167892886LL), (SMixB){ .d = 953.70312500, .i = (int32_t)(-733423656), .f = 60.500000f });
    g_abi_checks++;
    if ((r.a) != ((uint8_t)(144U))) {
        fprintf(stderr, "ABI_FAIL seed=1005 func=abi_small_0 side=caller param=ret.a expected=%u actual=%u\n", (unsigned int)((uint8_t)(144U)), (unsigned int)(r.a));
        exit(1);
    }
    }
    { SSse r = abi_small_1((int32_t)(-976092140), (SSse){ .a = 239.687500f, .b = -175.312500f, .c = 107.70312500 }, -241.01562500, (SMixA){ .b = (uint8_t)(157U), .f = 174.500000f, .d = -964.21875000 }, -80.312500f, (SMixB){ .d = -250.21875000, .i = (int32_t)(-850899655), .f = 31.312500f }, (int64_t)(-150489607810964671LL), (SInt){ .a = (uint8_t)(14U) });
    g_abi_checks++;
    if ((r.a) != (221.375000f)) {
        fprintf(stderr, "ABI_FAIL seed=1005 func=abi_small_1 side=caller param=ret.a expected=%.6f actual=%.6f\n", (double)(221.375000f), (double)(r.a));
        exit(1);
    }
    g_abi_checks++;
    if ((r.b) != (-116.062500f)) {
        fprintf(stderr, "ABI_FAIL seed=1005 func=abi_small_1 side=caller param=ret.b expected=%.6f actual=%.6f\n", (double)(-116.062500f), (double)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.c) != (-974.68750000)) {
        fprintf(stderr, "ABI_FAIL seed=1005 func=abi_small_1 side=caller param=ret.c expected=%.8f actual=%.8f\n", (double)(-974.68750000), (double)(r.c));
        exit(1);
    }
    }
    { SMixA r = abi_small_2((int32_t)(-4967139), (SMixA){ .b = (uint8_t)(4U), .f = 156.250000f, .d = 285.93750000 }, -334.82812500, (SMixB){ .d = 745.21875000, .i = (int32_t)(935584503), .f = 30.812500f }, 41.687500f, (SInt){ .a = (uint8_t)(82U) }, (int64_t)(223107858778891682LL), (SSse){ .a = -68.625000f, .b = 38.625000f, .c = -30.43750000 });
    g_abi_checks++;
    if ((r.b) != ((uint8_t)(216U))) {
        fprintf(stderr, "ABI_FAIL seed=1005 func=abi_small_2 side=caller param=ret.b expected=%u actual=%u\n", (unsigned int)((uint8_t)(216U)), (unsigned int)(r.b));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (59.500000f)) {
        fprintf(stderr, "ABI_FAIL seed=1005 func=abi_small_2 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(59.500000f), (double)(r.f));
        exit(1);
    }
    g_abi_checks++;
    if ((r.d) != (-981.68750000)) {
        fprintf(stderr, "ABI_FAIL seed=1005 func=abi_small_2 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(-981.68750000), (double)(r.d));
        exit(1);
    }
    }
    { SMixB r = abi_small_3((int32_t)(-510464380), (SMixB){ .d = 834.90625000, .i = (int32_t)(-917086566), .f = -175.625000f }, -782.03125000, (SInt){ .a = (uint8_t)(4U) }, -31.250000f, (SSse){ .a = 224.312500f, .b = -234.375000f, .c = -272.12500000 }, (int64_t)(80848182171834533LL), (SMixA){ .b = (uint8_t)(13U), .f = -92.125000f, .d = -807.79687500 });
    g_abi_checks++;
    if ((r.d) != (646.40625000)) {
        fprintf(stderr, "ABI_FAIL seed=1005 func=abi_small_3 side=caller param=ret.d expected=%.8f actual=%.8f\n", (double)(646.40625000), (double)(r.d));
        exit(1);
    }
    g_abi_checks++;
    if ((r.i) != ((int32_t)(234272654))) {
        fprintf(stderr, "ABI_FAIL seed=1005 func=abi_small_3 side=caller param=ret.i expected=%d actual=%d\n", (int)((int32_t)(234272654)), (int)(r.i));
        exit(1);
    }
    g_abi_checks++;
    if ((r.f) != (60.000000f)) {
        fprintf(stderr, "ABI_FAIL seed=1005 func=abi_small_3 side=caller param=ret.f expected=%.6f actual=%.6f\n", (double)(60.000000f), (double)(r.f));
        exit(1);
    }
    }
    printf("ABI_OK seed=1005 checks=%d\n", g_abi_checks);
    return 0;
}
