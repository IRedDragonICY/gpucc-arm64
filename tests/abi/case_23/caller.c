/* Auto-generated ABI caller (seed=5002) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { int64_t r = abi_variadic_mix("siildlddddsiddlldlid", (int32_t)(800471133), 423.12500000, (int64_t)(59146160053232269LL), 508.60937500, "vstr_5002_0", (int)(249809785), (int)(-333995437), (long long)(148918682345352239LL), 451.48437500, (long long)(-48099253035722676LL), 348.18750000, 38.62500000, 171.53125000, -377.40625000, "vstr_5002_10", (int)(-12565912), -461.56250000, 878.17187500, (long long)(230910396475576964LL), (long long)(20159625093182785LL), -7.85937500, (long long)(-156554911977087617LL), (int)(-949405029), 525.81250000);
    g_abi_checks++;
    if ((r) != ((int64_t)(16187573875726163LL))) {
        fprintf(stderr, "ABI_FAIL seed=5002 func=abi_variadic_mix side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(16187573875726163LL)), (long long)(r));
        exit(1);
    }
    }
    printf("ABI_OK seed=5002 checks=%d\n", g_abi_checks);
    return 0;
}
