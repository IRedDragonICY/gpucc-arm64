/* Auto-generated ABI caller (seed=5003) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { int64_t r = abi_variadic_mix("liddlddldddllisdidis", (int32_t)(-666856582), 302.71875000, (int64_t)(224407660980712987LL), 587.03125000, (long long)(-114770039561745282LL), (int)(-866430037), 989.54687500, 754.87500000, (long long)(-167124551749896800LL), -684.12500000, -928.04687500, (long long)(-227350002596872465LL), 363.43750000, 818.85937500, -168.98437500, (long long)(103124690121680500LL), (long long)(-268776156022901715LL), (int)(549213057), "vstr_5003_14", -1022.75000000, (int)(587054022), -625.01562500, (int)(500695948), "vstr_5003_19");
    g_abi_checks++;
    if ((r) != ((int64_t)(225537129025380358LL))) {
        fprintf(stderr, "ABI_FAIL seed=5003 func=abi_variadic_mix side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(225537129025380358LL)), (long long)(r));
        exit(1);
    }
    }
    printf("ABI_OK seed=5003 checks=%d\n", g_abi_checks);
    return 0;
}
