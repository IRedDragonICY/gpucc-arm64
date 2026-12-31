// Irreducible CFG torture: two mutually-reachable loop headers (`state_a` <-> `state_b`)
// entered dynamically depending on input parity! Defeats natural-loop-only dominator assumptions.
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

__attribute__((noinline))
static uint64_t irreducible_ping_pong(uint32_t bits, int steps, int start_b) {
    uint64_t acc = 0x1234ULL;
    int rem = steps;
    uint32_t cur = bits;

    if (start_b) {
        goto header_b;
    }

header_a:
    if (rem <= 0) goto done;
    rem--;
    acc = acc * 33ULL + (uint64_t)(cur & 0xFFu) + 1ULL;
    cur = (cur >> 1) ^ ((cur & 1u) ? 0xEDB88320u : 0u);
    if ((cur & 3u) != 0u) {
        goto header_b;
    }
    goto header_a;

header_b:
    if (rem <= 0) goto done;
    rem--;
    acc = (acc ^ ((uint64_t)(cur & 0xFFFFu) * 17ULL)) + 7ULL;
    cur = (cur >> 1) ^ ((cur & 1u) ? 0x82F63B78u : 0x11u);
    if ((cur & 1u) == 0u) {
        goto header_a;
    }
    goto header_b;

done:
    return acc ^ (uint64_t)cur;
}

int main(void) {
    int s = g_seed;
    uint64_t r_a = irreducible_ping_pong(0xCAFEBABEu * (uint32_t)s, 40, 0);
    uint64_t r_b = irreducible_ping_pong(0xCAFEBABEu * (uint32_t)s, 40, 1);

    if (r_a == r_b || r_a == 0 || r_b == 0) {
        printf("FAIL 11_irreducible_cfg_ping_pong r_a=0x%llx r_b=0x%llx\n",
               (unsigned long long)r_a, (unsigned long long)r_b);
        return 1;
    }

    uint64_t cks = r_a ^ (r_b * 0x9E3779B97F4A7C15ULL);
    printf("OK 11_irreducible_cfg_ping_pong checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
