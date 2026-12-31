#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define SRC_CAP 131072
#define HASH_BITS 12
#define HASH_SIZE (1 << HASH_BITS)
#define WIN_MASK 4095
#define BASE_REPS 12

static volatile uint32_t g_seed = 0x27D4EB2Fu;
static volatile uint64_t g_sink = 0;

static inline uint32_t hash3(const uint8_t *p) {
    uint32_t v = ((uint32_t)p[0] << 16) | ((uint32_t)p[1] << 8) | (uint32_t)p[2];
    return (v * 2654435761u) >> (32 - HASH_BITS);
}

__attribute__((noinline))
static size_t lz77_compress(const uint8_t *src, size_t src_len, uint8_t *dst) {
    int32_t head[HASH_SIZE];
    int32_t prev[WIN_MASK + 1];
    for (int i = 0; i < HASH_SIZE; i++) head[i] = -1;
    for (int i = 0; i <= WIN_MASK; i++) prev[i] = -1;

    size_t out = 0;
    size_t pos = 0;
    while (pos < src_len) {
        int best_len = 0;
        int best_dist = 0;

        if (pos + 3 <= src_len) {
            uint32_t h = hash3(src + pos);
            int32_t cand = head[h];
            head[h] = (int32_t)pos;
            prev[pos & WIN_MASK] = cand;

            int max_l = 66;
            if (pos + (size_t)max_l > src_len) {
                max_l = (int)(src_len - pos);
            }
            int chain = 0;
            while (cand >= 0 && (int32_t)pos - cand <= WIN_MASK && chain < 16) {
                const uint8_t *a = src + pos;
                const uint8_t *b = src + cand;
                int probe = (best_len >= 2) ? best_len : 1;
                if (probe < max_l && a[0] == b[0] && a[probe] == b[probe]) {
                    int l = 0;
                    while (l < max_l && a[l] == b[l]) {
                        l++;
                    }
                    if (l >= 4 && l > best_len) {
                        best_len = l;
                        best_dist = (int)((int32_t)pos - cand);
                        if (l == max_l) break;
                    }
                }
                cand = prev[cand & WIN_MASK];
                chain++;
            }
        }

        if (best_len >= 4) {
            /* Match token: [0xFF, len - 4 (0..62), dist_lo, dist_hi] */
            dst[out++] = 0xFFu;
            dst[out++] = (uint8_t)(best_len - 4);
            dst[out++] = (uint8_t)(best_dist & 0xFF);
            dst[out++] = (uint8_t)((best_dist >> 8) & 0xFF);
            for (int k = 1; k < best_len; k++) {
                size_t p2 = pos + (size_t)k;
                if (p2 + 3 <= src_len) {
                    uint32_t h2 = hash3(src + p2);
                    prev[p2 & WIN_MASK] = head[h2];
                    head[h2] = (int32_t)p2;
                }
            }
            pos += (size_t)best_len;
        } else {
            uint8_t lit = src[pos++];
            if (lit == 0xFFu) {
                dst[out++] = 0xFFu;
                dst[out++] = 0xFEu;
            } else {
                dst[out++] = lit;
            }
        }
    }
    return out;
}

__attribute__((noinline))
static size_t lz77_decompress(const uint8_t *src, size_t clen, uint8_t *dst, size_t max_out) {
    size_t in = 0;
    size_t out = 0;
    while (in < clen) {
        uint8_t tag = src[in++];
        if (tag != 0xFFu) {
            if (out >= max_out) return 0;
            dst[out++] = tag;
        } else {
            uint8_t code = src[in++];
            if (code == 0xFEu) {
                if (out >= max_out) return 0;
                dst[out++] = 0xFFu;
            } else {
                int len = (int)code + 4;
                int dist = (int)src[in] | ((int)src[in + 1] << 8);
                in += 2;
                if (dist <= 0 || (size_t)dist > out || out + (size_t)len > max_out) return 0;
                for (int k = 0; k < len; k++) {
                    dst[out] = dst[out - (size_t)dist];
                    out++;
                }
            }
        }
    }
    return out;
}

__attribute__((noinline))
static uint64_t run_bench(int reps, uint32_t seed) {
    static const char *tokens[16] = {
        "static inline ", "uint64_t ", "return ", "for (int i = 0; i < n; i++) ",
        "acc ^= val * 0x9E37; ", "if (ptr != NULL) ", "struct Node *next; ", "const double * restrict ",
        "switch (kind) { case 0: ", "break; default: ", "while (avail != 0) ", "dst[out++] = src[pos++]; ",
        "matrix_tile_64x64(", "chacha20_quarter_round(", "sha256_compress(", "checksum_ok\n"
    };

    uint8_t *corpus = (uint8_t *)malloc(SRC_CAP);
    uint8_t *comp   = (uint8_t *)malloc(SRC_CAP * 2);
    uint8_t *decomp = (uint8_t *)malloc(SRC_CAP);
    if (!corpus || !comp || !decomp) {
        free(corpus); free(comp); free(decomp);
        return 0;
    }

    uint32_t st = seed;
    size_t fill = 0;
    while (fill < SRC_CAP) {
        st = st * 1664525u + 1013904223u;
        const char *tok = tokens[(st >> 28) & 15u];
        size_t tlen = strlen(tok);
        if (fill + tlen > SRC_CAP) tlen = SRC_CAP - fill;
        memcpy(corpus + fill, tok, tlen);
        fill += tlen;
        if (fill < SRC_CAP && ((st >> 20) & 3u) == 0u) {
            corpus[fill++] = (uint8_t)(st & 0xFFu);
        }
    }

    uint64_t h = 0xCBF29CE484222325ULL;
    size_t clen = 0;
    for (int r = 0; r < reps; r++) {
        corpus[(size_t)(r * 997) & (SRC_CAP - 1u)] = (uint8_t)((seed + (uint32_t)r * 37u) & 0xFFu);
        clen = lz77_compress(corpus, SRC_CAP, comp);
        h ^= (uint64_t)clen;
        h *= 0x100000001B3ULL;
        h ^= (uint64_t)comp[(clen >> 1) & (clen - 1u)];
        h *= 0x100000001B3ULL;
    }

    size_t dlen = lz77_decompress(comp, clen, decomp, SRC_CAP);
    if (dlen != SRC_CAP || memcmp(corpus, decomp, SRC_CAP) != 0) {
        free(corpus); free(comp); free(decomp);
        return 0xBAD00000BAD00008ULL;
    }

    for (size_t i = 0; i < clen; i += 3) {
        h ^= (uint64_t)comp[i];
        h *= 0x100000001B3ULL;
    }

    free(corpus);
    free(comp);
    free(decomp);
    return h;
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }
    int reps = BASE_REPS / div;
    if (reps < 1) reps = 1;

    uint64_t csum = run_bench(reps, g_seed);
    g_sink = csum;

    const uint64_t expected_full = 0x3396785961D12BAAULL;
    const uint64_t expected_quick = 0x1105AF1702FD84B7ULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL lz77_hash_compress: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL lz77_hash_compress(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH lz77_hash_compress checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
