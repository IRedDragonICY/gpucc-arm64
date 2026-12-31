// Store-to-load forwarding width mismatch trap (little-endian x86-64):
// uint64_t write followed by uint8_t/uint16_t/uint32_t sub-word loads, and narrow overwrites
// followed by wide uint64_t reload (both on local stack union and via pointer).
#include <stdint.h>
#include <stdio.h>

static volatile int g_seed = 1;

union SubWord64 {
    uint64_t u64;
    uint32_t u32[2];
    uint16_t u16[4];
    uint8_t  u8[8];
    int8_t   s8[8];
    int16_t  s16[4];
};

struct FrameBox {
    uint32_t guard_lo;
    union SubWord64 slot;
    uint32_t guard_hi;
};

__attribute__((noinline))
static uint64_t wide_to_narrow_stack(uint64_t v) {
    union SubWord64 local;
    local.u64 = v;
    uint64_t b0 = local.u8[0];
    uint64_t b5 = local.u8[5];
    uint64_t h1 = local.u16[1];
    uint64_t h3 = local.u16[3];
    uint64_t w1 = local.u32[1];
    int64_t  sb7 = local.s8[7];
    int64_t  sh2 = local.s16[2];
    return b0 + (b5 << 8) + (h1 << 16) + (h3 << 32) + w1 + (uint64_t)sb7 + (uint64_t)sh2;
}

__attribute__((noinline))
static uint64_t narrow_to_wide_stack(uint64_t init, uint16_t patch16, uint8_t patch8, uint32_t patch32) {
    struct FrameBox fb;
    fb.guard_lo = 0x11223344u;
    fb.guard_hi = 0x55667788u;
    fb.slot.u64 = init;
    fb.slot.u16[1] = patch16;   // bytes 2..3
    fb.slot.u8[6] = patch8;     // byte 6
    fb.slot.u32[0] ^= patch32;  // bytes 0..3
    if (fb.guard_lo != 0x11223344u || fb.guard_hi != 0x55667788u) {
        return 0xDEADULL;
    }
    return fb.slot.u64;
}

__attribute__((noinline))
static uint64_t subword_ptr_loop(union SubWord64 *p, int n) {
    uint64_t acc = 0;
    for (int i = 0; i < n; ++i) {
        p->u64 = 0x8070605040302010ULL + (uint64_t)i * 0x0101010101010101ULL;
        p->u8[i & 7] ^= (uint8_t)(0xA5u + (unsigned)i);
        p->u16[(i >> 1) & 3] += (uint16_t)(i * 19 + 3);
        acc ^= p->u64 + (uint64_t)p->u32[1] + (uint64_t)p->u8[(i + 3) & 7];
    }
    return acc;
}

int main(void) {
    uint64_t base = 0xFEDCBA9876543210ULL * (uint64_t)g_seed;
    // LE bytes: 10 32 54 76 98 BA DC FE
    // u8[0]=0x10, u8[5]=0xBA, u16[1]=0x7654, u16[3]=0xFEDC, u32[1]=0xFEDCBA98,
    // s8[7]=(int8_t)0xFE=-2, s16[2]=(int16_t)0xBA98=-17768
    uint64_t r1 = wide_to_narrow_stack(base);
    uint64_t exp1 = 0x10ULL + (0xBAULL << 8) + (0x7654ULL << 16) + (0xFEDCULL << 32)
                  + 0xFEDCBA98ULL + (uint64_t)(int64_t)(-2) + (uint64_t)(int64_t)(-17768);
    if (r1 != exp1) {
        printf("FAIL 09_subword_store_load_forwarding r1=0x%llx exp=0x%llx\n",
               (unsigned long long)r1, (unsigned long long)exp1);
        return 1;
    }

    uint64_t r2 = narrow_to_wide_stack(0x0102030405060708ULL, 0xBEEFu, 0xCCu, 0x00FF00FFu);
    // init LE: 08 07 06 05 04 03 02 01
    // u16[1]=0xBEEF -> 08 07 EF BE 04 03 02 01 (u32[0] = 0xBEEF0708)
    // u8[6]=0xCC    -> 08 07 EF BE 04 03 CC 01
    // u32[0]^=0x00FF00FF -> 0xBE1007F7 -> overall u64 = 0x01CC0304BE1007F7
    if (r2 != 0x01CC0304BE1007F7ULL) {
        printf("FAIL 09_subword_store_load_forwarding r2=0x%016llx\n", (unsigned long long)r2);
        return 2;
    }

    union SubWord64 box;
    box.u64 = 0;
    uint64_t r3 = subword_ptr_loop(&box, 24);
    uint64_t cks = r1 ^ r2 ^ r3;
    printf("OK 09_subword_store_load_forwarding checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
