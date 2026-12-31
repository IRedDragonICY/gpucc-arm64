/* Auto-generated ABI caller (seed=4005) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { int64_t r = abi_deep_spill_all((int8_t)(58), (uint8_t)(68U), (int16_t)(2073), (uint16_t)(10943U), (int32_t)(-873576357), (SSpillInt16){ .a = (int64_t)(-269226590518907453LL), .b = (uint64_t)(464810479850629727ULL) }, (uint32_t)(726180460U), (int64_t)(-30331918934603364LL), (uint64_t)(167377791999267519ULL), (_Bool)0, 116.750000f, 506.90625000, 45.375000f, 295.79687500, -27.812500f, 236.48437500, 36.312500f, (SSpillSse16){ .a = 547.28125000, .b = 845.78125000 }, 778.85937500, 191.312500f, -16.39062500, (SSpillMix16){ .a = 0.625000f, .b = -173.062500f, .q = (int64_t)(-115701905293815504LL) }, (int32_t)(650166799), 418.40625000);
    g_abi_checks++;
    if ((r) != ((int64_t)(-41607791536386284LL))) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_all side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(-41607791536386284LL)), (long long)(r));
        exit(1);
    }
    }
    { double r = abi_deep_spill_rand((int32_t)(-961552875), (_Bool)0, (uint64_t)(549133011035207056ULL), (_Bool)0, (SSpillSse16){ .a = -16.23437500, .b = -758.65625000 }, 516.31250000, (int8_t)(13), (uint32_t)(3590812448U), (int16_t)(-17233), (uint16_t)(28066U), (int64_t)(82451133092047170LL), (SSpillSse16){ .a = -31.45312500, .b = 416.67187500 }, (_Bool)0, (uint64_t)(627929020127915359ULL), (uint16_t)(47165U), (int16_t)(6809), (SSpillMix16){ .a = 194.250000f, .b = 182.437500f, .q = (int64_t)(21552502164133LL) }, (int32_t)(-663758877));
    g_abi_checks++;
    if ((r) != (-227.17187500)) {
        fprintf(stderr, "ABI_FAIL seed=4005 func=abi_deep_spill_rand side=caller param=ret expected=%.8f actual=%.8f\n", (double)(-227.17187500), (double)(r));
        exit(1);
    }
    }
    printf("ABI_OK seed=4005 checks=%d\n", g_abi_checks);
    return 0;
}
