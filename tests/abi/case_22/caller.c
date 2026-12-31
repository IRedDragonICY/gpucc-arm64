/* Auto-generated ABI caller (seed=5001) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { int64_t r = abi_variadic_mix("dddlddddlliiddslisli", (int32_t)(-738289327), -488.21875000, (int64_t)(95988160441961584LL), 203.50000000, 970.34375000, 29.79687500, 1003.23437500, (long long)(-249722356142680136LL), -766.31250000, -531.51562500, 33.68750000, -897.28125000, (long long)(188920145944056868LL), (long long)(150982591315325708LL), (int)(985014905), (int)(-153487805), -921.15625000, 138.60937500, "vstr_5001_14", (long long)(82819279102726160LL), (int)(-955866370), "vstr_5001_17", (long long)(-121222038237962463LL), (int)(-539912160));
    g_abi_checks++;
    if ((r) != ((int64_t)(-147502992120200916LL))) {
        fprintf(stderr, "ABI_FAIL seed=5001 func=abi_variadic_mix side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(-147502992120200916LL)), (long long)(r));
        exit(1);
    }
    }
    printf("ABI_OK seed=5001 checks=%d\n", g_abi_checks);
    return 0;
}
