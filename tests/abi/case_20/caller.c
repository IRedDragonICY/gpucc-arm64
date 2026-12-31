/* Auto-generated ABI caller (seed=4004) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { int64_t r = abi_deep_spill_all((int8_t)(-82), (uint8_t)(246U), (int16_t)(-8042), (uint16_t)(37981U), (int32_t)(-916697993), (SSpillInt16){ .a = (int64_t)(-156490893199314571LL), .b = (uint64_t)(314186231259381397ULL) }, (uint32_t)(2436704415U), (int64_t)(235642974374035947LL), (uint64_t)(935495315583253192ULL), (_Bool)1, 91.812500f, -54.75000000, 144.250000f, 686.18750000, 221.062500f, 799.09375000, 79.500000f, (SSpillSse16){ .a = -316.10937500, .b = 523.20312500 }, 326.78125000, -132.687500f, 913.76562500, (SSpillMix16){ .x = (int16_t)(-14766), .y = (uint16_t)(52409U), .z = -166.875000f, .w = -173.687500f }, (int32_t)(-677781404), -982.89062500);
    g_abi_checks++;
    if ((r) != ((int64_t)(280213337116264677LL))) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_all side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(280213337116264677LL)), (long long)(r));
        exit(1);
    }
    }
    { double r = abi_deep_spill_rand((uint16_t)(31294U), (uint16_t)(4395U), (uint8_t)(176U), 544.42187500, (SSpillInt16){ .a = (int64_t)(-38699142485376214LL), .b = (uint64_t)(749991846772738597ULL) }, (uint64_t)(411023823436608019ULL), (uint8_t)(102U), (int32_t)(343831343), (int64_t)(-181135257843861012LL), (_Bool)0, (uint32_t)(1882720370U), (SSpillMix16){ .x = (int16_t)(-5057), .y = (uint16_t)(61050U), .z = -204.250000f, .w = 88.312500f }, (uint16_t)(21437U), (uint8_t)(55U), -89.12500000, (uint8_t)(73U), (SSpillSse16){ .a = 890.93750000, .b = -152.15625000 }, (int32_t)(900317807));
    g_abi_checks++;
    if ((r) != (-209.95312500)) {
        fprintf(stderr, "ABI_FAIL seed=4004 func=abi_deep_spill_rand side=caller param=ret expected=%.8f actual=%.8f\n", (double)(-209.95312500), (double)(r));
        exit(1);
    }
    }
    printf("ABI_OK seed=4004 checks=%d\n", g_abi_checks);
    return 0;
}
