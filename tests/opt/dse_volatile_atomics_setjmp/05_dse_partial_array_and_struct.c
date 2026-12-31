// DSE partial-overwrite hazard on structs and byte buffers:
// Bulk initialization (`memset` / struct assignment) followed by partial field/slice overwrites
// MUST NOT eliminate the initial bulk store for the non-overwritten bytes/fields!
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static volatile int g_seed = 1;

struct Frame {
    int32_t a;
    int32_t b;
    int32_t c;
    int32_t d;
};

__attribute__((noinline))
static void partial_struct_overwrite(struct Frame *out, const struct Frame *init, int32_t new_b) {
    *out = *init;
    out->b = new_b;
    out->d = new_b * 2;
}

__attribute__((noinline))
static uint64_t partial_buffer_memset_dse(int fill_byte, int patch_off) {
    uint8_t buf[32];
    memset(buf, fill_byte, sizeof(buf));
    // Overwrite middle 16 bytes only; outer bytes [0..patch_off-1] and [patch_off+16..31] stay live!
    memset(buf + patch_off, 0x11, 16);

    uint64_t h = 0;
    for (int i = 0; i < 32; ++i) {
        h = h * 131ULL + (uint64_t)buf[i];
    }
    return h;
}

int main(void) {
    int s = g_seed;
    struct Frame init = {101 * s, 202 * s, 303 * s, 404 * s};
    struct Frame out = {0, 0, 0, 0};

    partial_struct_overwrite(&out, &init, 999 * s);
    if (out.a != 101 || out.b != 999 || out.c != 303 || out.d != 1998) {
        printf("FAIL 05_dse_partial_array_and_struct out={%d,%d,%d,%d}\n",
               out.a, out.b, out.c, out.d);
        return 1;
    }

    uint64_t h = partial_buffer_memset_dse(0x5A * s, 8);
    uint64_t exp_h = 0;
    for (int i = 0; i < 32; ++i) {
        uint8_t b = (i >= 8 && i < 24) ? 0x11u : 0x5Au;
        exp_h = exp_h * 131ULL + (uint64_t)b;
    }
    if (h != exp_h) {
        printf("FAIL 05_dse_partial_array_and_struct buf h=0x%llx exp=0x%llx\n",
               (unsigned long long)h, (unsigned long long)exp_h);
        return 2;
    }

    uint64_t cks = h ^ (uint64_t)(uint32_t)out.a ^ ((uint64_t)(uint32_t)out.c << 16);
    printf("OK 05_dse_partial_array_and_struct checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
