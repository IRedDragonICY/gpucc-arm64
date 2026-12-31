// OPT-PASS: dse_overwritten_stores
// OPT-FUNC: opt_dse_overwrite
// OPT-TARGET-O2-IR-NOT: 0x1b207
// OPT-TARGET-O2-ASM-NOT: 0x1b207
// OPT-TARGET-O2-METRIC: ir_ops_lt_o0

// White-box target 08 (target -O2):
// Dead Store Elimination removes killed stores (`*p = 111111` [0x1b207], `*p = 222222`) overwritten by `*p = v`,
// as well as dead unread local stack stores.
#include <stdint.h>
#include <stdio.h>

static volatile long g_seed = 1;

__attribute__((noinline))
long opt_dse_overwrite(long *p, long v) {
    long dead_local = 111111L;
    dead_local = 222222L;
    (void)dead_local;
    *p = 111111L; // 0x1b207 -> killed immediately by subsequent stores to *p
    *p = 222222L;
    *p = v;
    return v + 3L;
}

int main(void) {
    long slot = -1;
    long v = 420L * g_seed;
    long ret = opt_dse_overwrite(&slot, v);
    if (slot != 420L || ret != 423L) {
        printf("FAIL 08_dse_overwritten_stores slot=%ld ret=%ld\n", slot, ret);
        return 1;
    }
    uint64_t cks = ((uint64_t)slot << 16) ^ (uint64_t)ret;
    printf("OK 08_dse_overwritten_stores checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
