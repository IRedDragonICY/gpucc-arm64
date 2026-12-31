#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef SCALE_DIV
#define SCALE_DIV 1
#endif

#define BOARD_N 13

static volatile uint32_t g_board_n = BOARD_N;
static volatile uint64_t g_sink = 0;

typedef struct {
    uint64_t solutions;
    uint64_t sig_hash;
} QueensRes;

static inline uint32_t popcnt_u32(uint32_t x) {
    x = x - ((x >> 1) & 0x55555555u);
    x = (x & 0x33333333u) + ((x >> 2) & 0x33333333u);
    return (((x + (x >> 4)) & 0x0F0F0F0Fu) * 0x01010101u) >> 24;
}

static inline uint32_t ctz_bit(uint32_t bit) {
    return popcnt_u32(bit - 1u);
}

static void nqueens_dfs(uint32_t all_mask, uint32_t cols, uint32_t diag_l, uint32_t diag_r,
                        uint64_t weight, uint64_t path_sig, QueensRes *res) {
    if (cols == all_mask) {
        res->solutions += weight;
        res->sig_hash ^= (path_sig + weight) * 0x9E3779B97F4A7C15ULL;
        res->sig_hash = (res->sig_hash << 13) | (res->sig_hash >> 51);
        return;
    }

    uint32_t avail = all_mask & ~(cols | diag_l | diag_r);
    while (avail != 0u) {
        uint32_t bit = avail & (0u - avail);
        avail ^= bit;
        uint32_t col_idx = ctz_bit(bit);
        uint64_t next_sig = path_sig * 17ULL + (uint64_t)(col_idx + 1u);
        nqueens_dfs(all_mask,
                    cols | bit,
                    (diag_l | bit) << 1,
                    (diag_r | bit) >> 1,
                    weight,
                    next_sig,
                    res);
    }
}

__attribute__((noinline))
static uint64_t solve_nqueens(uint32_t n, uint32_t max_first_cols) {
    uint32_t all_mask = (1u << n) - 1u;
    uint32_t half = n >> 1;
    QueensRes res;
    res.solutions = 0;
    res.sig_hash = 0x243F6A8885A308D3ULL;

    /* Symmetry-reduced N-Queens (N=13): columns 0..5 count x2, middle column 6 counts x1 -> 73,712 solutions */
    uint32_t limit = ((n & 1u) != 0u) ? (half + 1u) : half;
    if (max_first_cols < limit) {
        limit = max_first_cols;
    }
    for (uint32_t c = 0; c < limit; c++) {
        uint32_t bit = 1u << c;
        uint64_t weight = (c < half) ? 2ULL : 1ULL;
        nqueens_dfs(all_mask, bit, bit << 1, bit >> 1, weight, (uint64_t)(c + 1u), &res);
    }

    if (n == 13u && max_first_cols >= 7u && res.solutions != 73712ULL) {
        return 0xBAD00000BAD00011ULL;
    }
    return res.sig_hash ^ (res.solutions * 0xBF58476D1CE4E5B9ULL);
}

int main(int argc, char **argv) {
    int div = SCALE_DIV;
    if (argc > 1) {
        int v = atoi(argv[1]);
        if (v > 0) div = v;
    }

    uint32_t n = g_board_n;
    uint32_t max_first_cols = (n >> 1) + 1u;
    if (div > 1) {
        max_first_cols = max_first_cols / (uint32_t)div;
        if (max_first_cols < 1u) max_first_cols = 1u;
    }

    uint64_t csum = solve_nqueens(n, max_first_cols);
    g_sink = csum;

    const uint64_t expected_full = 0x29804D9991F0F32DULL;
    const uint64_t expected_quick = 0x4110882EB6A10A4CULL;
    if (div == 1 && csum != expected_full) {
        fprintf(stderr, "FAIL bitboard_nqueens: got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_full);
        return 1;
    }
    if (div == 8 && csum != expected_quick) {
        fprintf(stderr, "FAIL bitboard_nqueens(quick): got 0x%016llx expected 0x%016llx\n",
                (unsigned long long)csum, (unsigned long long)expected_quick);
        return 1;
    }
    printf("BENCH bitboard_nqueens checksum=0x%016llx OK\n", (unsigned long long)csum);
    return 0;
}
