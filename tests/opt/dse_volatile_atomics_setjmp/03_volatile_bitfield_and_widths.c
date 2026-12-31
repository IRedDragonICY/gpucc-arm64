// Narrow `volatile` memory widths (8/16/32/64-bit) & adjacent non-volatile neighbor isolation.
// Store coalescing must NEVER merge or widen adjacent `volatile` accesses!
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

struct HwRegs {
    volatile uint8_t  cmd;
    volatile uint8_t  status;
    volatile uint16_t count;
    volatile uint32_t addr;
    uint32_t          shadow_nonvol;
    volatile uint64_t timestamp;
};

__attribute__((noinline))
static uint64_t exercise_hw_regs(struct HwRegs *r, int rounds) {
    uint64_t acc = 0;
    for (int i = 0; i < rounds; ++i) {
        r->cmd = (uint8_t)(0x10u + (unsigned)i);
        r->status = (uint8_t)(r->status ^ 0x03u);
        r->count = (uint16_t)(r->count + 5u);
        r->addr = 0x80000000u + (uint32_t)(i * 64);
        r->shadow_nonvol += (uint32_t)(i + 1);
        r->timestamp += 1000ULL + (uint64_t)r->cmd;

        acc ^= (uint64_t)r->cmd + ((uint64_t)r->status << 8) + ((uint64_t)r->count << 16)
             + ((uint64_t)r->addr << 24) + r->timestamp + (uint64_t)r->shadow_nonvol;
    }
    return acc;
}

int main(void) {
    struct HwRegs hw;
    hw.cmd = 1;
    hw.status = (uint8_t)(0xA0u * (unsigned)g_seed);
    hw.count = 100u;
    hw.addr = 0u;
    hw.shadow_nonvol = 7u;
    hw.timestamp = 50000ULL;

    uint64_t cks = exercise_hw_regs(&hw, 16);
    if (hw.cmd != 0x1Fu || hw.status != 0xA0u || hw.count != 180u || hw.shadow_nonvol != 143u) {
        printf("FAIL 03_volatile_bitfield_and_widths cmd=0x%x st=0x%x cnt=%u sh=%u\n",
               hw.cmd, hw.status, hw.count, hw.shadow_nonvol);
        return 1;
    }

    printf("OK 03_volatile_bitfield_and_widths checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
