/* Auto-generated ABI caller (seed=4001) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { int64_t r = abi_deep_spill_all((int8_t)(-87), (uint8_t)(64U), (int16_t)(-7406), (uint16_t)(25318U), (int32_t)(514860300), (SSpillInt16){ .a = (int64_t)(282880698207466270LL), .b = (uint64_t)(327422569034723939ULL) }, (uint32_t)(2796883617U), (int64_t)(-176245337131664072LL), (uint64_t)(113676488380442189ULL), (_Bool)0, -254.625000f, 44.25000000, 13.187500f, 43.89062500, 230.437500f, 991.64062500, 159.937500f, (SSpillSse16){ .a = -31.96875000, .b = 338.09375000 }, 953.84375000, -255.687500f, 572.53125000, (SSpillMix16){ .a = -167.500000f, .b = -190.437500f, .q = (int64_t)(-210112848387037714LL) }, (int32_t)(347348517), -155.23437500);
    g_abi_checks++;
    if ((r) != ((int64_t)(-23964455635422559LL))) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_all side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(-23964455635422559LL)), (long long)(r));
        exit(1);
    }
    }
    { double r = abi_deep_spill_rand((uint8_t)(85U), (uint32_t)(2747115800U), (uint8_t)(72U), (int32_t)(-124654251), (SSpillInt16){ .a = (int64_t)(-199175139888903205LL), .b = (uint64_t)(172769703911203166ULL) }, (int32_t)(-979682150), (int16_t)(19423), (uint64_t)(708348427220601024ULL), (_Bool)1, (int32_t)(107283872), -154.73437500, (SSpillInt16){ .a = (int64_t)(-173785907090592156LL), .b = (uint64_t)(11585135280851758ULL) }, -214.125000f, (_Bool)0, (int8_t)(19), (uint16_t)(25219U), (SSpillMix16){ .a = 9.687500f, .b = -52.812500f, .q = (int64_t)(270989207392249179LL) }, (int8_t)(-90));
    g_abi_checks++;
    if ((r) != (-402.60937500)) {
        fprintf(stderr, "ABI_FAIL seed=4001 func=abi_deep_spill_rand side=caller param=ret expected=%.8f actual=%.8f\n", (double)(-402.60937500), (double)(r));
        exit(1);
    }
    }
    printf("ABI_OK seed=4001 checks=%d\n", g_abi_checks);
    return 0;
}
