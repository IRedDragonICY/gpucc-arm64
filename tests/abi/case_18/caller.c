/* Auto-generated ABI caller (seed=4002) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { int64_t r = abi_deep_spill_all((int8_t)(52), (uint8_t)(77U), (int16_t)(-24981), (uint16_t)(23067U), (int32_t)(-757841814), (SSpillInt16){ .a = (int64_t)(-120262356591406322LL), .b = (uint64_t)(210795500403402566ULL) }, (uint32_t)(3974619666U), (int64_t)(-199071182145495497LL), (uint64_t)(149977431738719465ULL), (_Bool)0, 30.500000f, -882.54687500, -135.250000f, -962.87500000, -171.812500f, 37.25000000, -33.937500f, (SSpillSse16){ .a = -560.84375000, .b = -372.37500000 }, -254.45312500, 122.437500f, -356.18750000, (SSpillMix16){ .d = 39.56250000, .c = (int8_t)(29), .s = (int16_t)(-29106) }, (int32_t)(9810102), -305.29687500);
    g_abi_checks++;
    if ((r) != ((int64_t)(132568603146917117LL))) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_all side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(132568603146917117LL)), (long long)(r));
        exit(1);
    }
    }
    { double r = abi_deep_spill_rand((_Bool)0, (uint16_t)(44366U), (int64_t)(-90067179113168053LL), (int64_t)(112580827619305543LL), (SSpillInt16){ .a = (int64_t)(-270935604048184426LL), .b = (uint64_t)(1039395480850305194ULL) }, 664.10937500, (int32_t)(-421879999), (int32_t)(794410762), (uint64_t)(371334244430210023ULL), (uint16_t)(42435U), (uint64_t)(1106772215693613610ULL), (SSpillMix16){ .d = -1001.96875000, .c = (int8_t)(64), .s = (int16_t)(-29129) }, (int64_t)(113586796334600689LL), (uint32_t)(2377905783U), (int16_t)(-26904), (int32_t)(304782357), (SSpillMix16){ .d = 324.98437500, .c = (int8_t)(67), .s = (int16_t)(-25514) }, (int64_t)(-125559970131642549LL));
    g_abi_checks++;
    if ((r) != (1016.56250000)) {
        fprintf(stderr, "ABI_FAIL seed=4002 func=abi_deep_spill_rand side=caller param=ret expected=%.8f actual=%.8f\n", (double)(1016.56250000), (double)(r));
        exit(1);
    }
    }
    printf("ABI_OK seed=4002 checks=%d\n", g_abi_checks);
    return 0;
}
