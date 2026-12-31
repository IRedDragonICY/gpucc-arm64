/* Auto-generated ABI caller (seed=5004) */
#include "abi_common.h"

int g_abi_checks = 0;


int main(void) {
    { int64_t r = abi_variadic_mix("ddsddsidlliddldldiil", (int32_t)(299804780), 601.25000000, (int64_t)(-151716796203474035LL), -512.89062500, -338.90625000, 892.35937500, "vstr_5004_2", -901.35937500, -493.14062500, "vstr_5004_5", (int)(-114472910), 960.96875000, (long long)(91926160030620119LL), (long long)(23111732993862649LL), (int)(961084643), -819.31250000, 450.82812500, (long long)(-115562507854159597LL), -338.26562500, (long long)(197941356981011002LL), -199.67187500, (int)(269520010), (int)(-485059228), (long long)(-241031900795903588LL));
    g_abi_checks++;
    if ((r) != ((int64_t)(-252967316322428001LL))) {
        fprintf(stderr, "ABI_FAIL seed=5004 func=abi_variadic_mix side=caller param=ret expected=%lld actual=%lld\n", (long long)((int64_t)(-252967316322428001LL)), (long long)(r));
        exit(1);
    }
    }
    printf("ABI_OK seed=5004 checks=%d\n", g_abi_checks);
    return 0;
}
