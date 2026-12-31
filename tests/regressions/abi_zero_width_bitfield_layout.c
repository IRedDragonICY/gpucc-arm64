/*
 * Regression: Anonymous zero-width bitfield (`: 0`) struct layout ABI mismatch
 * Discovered by: scripts/fuzz_abi.py (bf_zero_align_12b / case_12..16)
 *
 * Symptom:
 *   Per System V AMD64 ABI (and ISO C99 6.7.2.1p11), an unnamed `: 0` bitfield
 *   forces the next bitfield to start at the next alignment boundary of its
 *   declared type (`unsigned int` -> offset 4 bytes). gpucc miscomputes field
 *   offsets after `unsigned int : 0;`, causing both by-value AND by-pointer
 *   cross-ABI mismatches against gcc/clang in both directions.
 *
 * Repro (single-TU layout check OR cross-TU -DCALLER / -DCALLEE):
 *   gcc -std=c99 -O2 tests/regressions/abi_zero_width_bitfield_layout.c -o /tmp/bf_gcc && /tmp/bf_gcc
 *   build/gpucc tests/regressions/abi_zero_width_bitfield_layout.c -o /tmp/bf_gpu && /tmp/bf_gpu
 *
 * Expected (gcc / clang): sizeof=12 offsetof(tail)=8 OK
 * Actual   (gpucc):       sizeof/offsetof match, but fields after `: 0` (c, d, tail) are corrupted
 *                         both by-value and through pointer (v=(55,-12,-1408,523511,0))
 */
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    unsigned int a : 6;
    signed int b : 5;
    unsigned int : 0;
    signed int c : 13;
    unsigned int d : 19;
    int16_t tail;
} SBfZero;

SBfZero check_bf(SBfZero v, SBfZero *p);

#if !defined(CALLER) || defined(CALLEE)
SBfZero check_bf(SBfZero v, SBfZero *p) {
    if (sizeof(SBfZero) != 12 || offsetof(SBfZero, tail) != 8) {
        fprintf(stderr, "FAIL layout: sizeof=%zu offsetof(tail)=%zu (expected 12, 8)\n",
                sizeof(SBfZero), offsetof(SBfZero, tail));
        exit(1);
    }
    if (v.a != 55 || v.b != -12 || v.c != -3000 || v.d != 400000U || v.tail != -777 ||
        p->c != -3000 || p->d != 400000U || p->tail != -777) {
        fprintf(stderr, "FAIL values: v=(%u,%d,%d,%u,%d) p=(%d,%u,%d)\n",
                v.a, v.b, v.c, v.d, v.tail, p->c, p->d, p->tail);
        exit(2);
    }
    p->d = 123456U;
    return (SBfZero){11, -3, 2000, 50000U, 888};
}
#endif

#if !defined(CALLEE) || defined(CALLER)
int main(void) {
    SBfZero x = {55, -12, -3000, 400000U, -777};
    SBfZero y = x;
    SBfZero r = check_bf(x, &y);
    if (y.d != 123456U || r.a != 11 || r.b != -3 || r.c != 2000 || r.d != 50000U || r.tail != 888) {
        fprintf(stderr, "FAIL ret: y.d=%u r=(%u,%d,%d,%u,%d)\n",
                y.d, r.a, r.b, r.c, r.d, r.tail);
        return 3;
    }
    printf("sizeof=%zu offsetof(tail)=%zu OK\n", sizeof(SBfZero), offsetof(SBfZero, tail));
    return 0;
}
#endif
