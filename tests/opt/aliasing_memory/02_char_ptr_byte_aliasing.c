// C11 6.5p7 character-type aliasing: unsigned char* and char* reading/mutating typed objects.
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static volatile int g_seed = 1;

struct Record {
    uint32_t magic;
    int16_t  delta;
    uint8_t  tag;
    uint8_t  pad;
    double   weight;
};

__attribute__((noinline))
static uint32_t xor_rotate_bytes_u32(uint32_t *val, uint8_t mask) {
    unsigned char *bp = (unsigned char *)val;
    unsigned char t0 = bp[0];
    bp[0] = (unsigned char)(bp[1] ^ mask);
    bp[1] = (unsigned char)(bp[2] ^ mask);
    bp[2] = (unsigned char)(bp[3] ^ mask);
    bp[3] = (unsigned char)(t0 ^ mask);
    return *val;
}

__attribute__((noinline))
static uint64_t inspect_and_flip_double_sign(double *dp) {
    char *cp = (char *)dp;
    // Little-endian x86-64: MSB with IEEE-754 sign bit is byte 7
    cp[7] = (char)((unsigned char)cp[7] ^ 0x80u);
    uint64_t hash = 1469598103934665603ULL;
    for (size_t i = 0; i < sizeof(double); ++i) {
        hash ^= (uint64_t)(unsigned char)cp[i];
        hash *= 1099511628211ULL;
    }
    return hash;
}

__attribute__((noinline))
static uint64_t mutate_struct_via_bytes(struct Record *rec, int rounds) {
    unsigned char *raw = (unsigned char *)rec;
    uint64_t acc = 0;
    for (int r = 0; r < rounds; ++r) {
        rec->magic += (uint32_t)(r + 1);
        raw[0] ^= (unsigned char)(0x5Au + r);
        raw[sizeof(uint32_t)] = (unsigned char)((unsigned)raw[sizeof(uint32_t)] + 3u);
        acc += (uint64_t)rec->magic + (uint64_t)(int64_t)rec->delta + (uint64_t)rec->tag;
    }
    return acc;
}

int main(void) {
    uint32_t v = 0x12345678u * (uint32_t)g_seed;
    // Little-endian bytes initially: 78 56 34 12
    // After rotate & ^ 0x0F: (56^0F)=59, (34^0F)=3B, (12^0F)=1D, (78^0F)=77 -> 0x771D3B59
    uint32_t out = xor_rotate_bytes_u32(&v, 0x0Fu);
    if (out != 0x771D3B59u || v != 0x771D3B59u) {
        printf("FAIL 02_char_ptr_byte_aliasing u32=0x%08x\n", out);
        return 1;
    }

    double d = 3.5 * (double)g_seed;
    uint64_t dh = inspect_and_flip_double_sign(&d);
    if (d != -3.5) {
        printf("FAIL 02_char_ptr_byte_aliasing double=%g\n", d);
        return 2;
    }

    struct Record rec;
    memset(&rec, 0, sizeof(rec));
    rec.magic = 0xCAFE0000u;
    rec.delta = -100;
    rec.tag = 7;
    rec.weight = 1.25;
    uint64_t sa = mutate_struct_via_bytes(&rec, 12);

    uint64_t cks = dh ^ sa ^ (uint64_t)out;
    printf("OK 02_char_ptr_byte_aliasing checksum=0x%016llx\n", (unsigned long long)cks);
    return 0;
}
