/* Auto-generated ABI caller (seed=4003) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { int64_t r = abi_deep_spill_all((int8_t)(20), (uint8_t)(75U), (int16_t)(-20308), (uint16_t)(58699U), (int32_t)(-238969516), (SSpillInt16){ .a = (int64_t)(-138325882680137257LL), .b = (uint64_t)(1026557716924065233ULL) }, (uint32_t)(790064846U), (int64_t)(-187571478422973001LL), (uint64_t)(89332712444241570ULL), (_Bool)1, 2.187500f, 836.50000000, -23.937500f, 310.32812500, 239.687500f, -958.12500000, 227.500000f, (SSpillSse16){ .a = 935.21875000, .b = 322.95312500 }, 491.14062500, -90.812500f, 13.23437500, (SSpillMix16){ .d = -787.21875000, .c = (int8_t)(-15), .s = (int16_t)(13616) }, (int32_t)(739538946), 730.39062500);
    g_abi_checks++;
    if ((r) != ((int64_t)(4954581875235284LL))) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_all side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(4954581875235284LL)), (long long)(r));
        exit(1);
    }
    }
    { double r = abi_deep_spill_rand((int32_t)(-331407327), (uint64_t)(230121898271582566ULL), (_Bool)1, (int32_t)(515595699), (SSpillMix16){ .d = -408.67187500, .c = (int8_t)(5), .s = (int16_t)(-26658) }, (int8_t)(-7), (uint8_t)(181U), 100.17187500, (int64_t)(-99039164638973784LL), (_Bool)1, -113.000000f, (SSpillMix16){ .d = 26.31250000, .c = (int8_t)(-110), .s = (int16_t)(15114) }, 547.96875000, (uint16_t)(55475U), (int64_t)(140689167481556973LL), (uint8_t)(142U), (SSpillSse16){ .a = 115.67187500, .b = -774.10937500 }, (int32_t)(-522383981));
    g_abi_checks++;
    if ((r) != (463.00000000)) {
        fprintf(stderr, "ABI_FAIL seed=4003 func=abi_deep_spill_rand side=caller param=ret expected=%.8f actual=%.8f\n", (double)(463.00000000), (double)(r));
        exit(1);
    }
    }
    printf("ABI_OK seed=4003 checks=%d\n", g_abi_checks);
    return 0;
}
