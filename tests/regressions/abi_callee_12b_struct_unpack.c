/*
 * Regression: System V AMD64 Cross-ABI callee unpack bug for 9..16-byte INTEGER structs
 * Discovered by: scripts/fuzz_abi.py (case_02, struct_12b_3i32, struct_16b_4i32, mix_fi_ff)
 *
 * Symptom:
 *   When GCC compiles caller (-DCALLER) and gpucc compiles callee (-DCALLEE),
 *   a 12-byte struct { int32_t a, b, c; } passed in (RSI, RDX) arrives in gpucc's
 *   callee with s.a (offset 0) and s.c (offset 8) intact, but s.b (offset 4,
 *   upper 32 bits of RSI) corrupted. Same occurs for { float a; int32_t i; float b, c; }
 *   and { int32_t a, b, c, d; }.
 *   Dir B (gpucc caller -> gcc callee) PASSES.
 *
 * Repro (Dir A: gcc caller -> gpucc callee):
 *   gcc -std=c99 -O2 -DCALLER -c tests/regressions/abi_callee_12b_struct_unpack.c -o /tmp/caller.o
 *   build/gpucc -c -DCALLEE tests/regressions/abi_callee_12b_struct_unpack.c -o /tmp/callee.o
 *   gcc /tmp/caller.o /tmp/callee.o -o /tmp/abi_repro && /tmp/abi_repro
 *
 * Expected (gcc <-> clang): exit 0 ("OK")
 * Actual   (gcc -> gpucc):  exit 1 ("FAIL: s.b=...")
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    int32_t a;
    int32_t b;
    int32_t c;
} S12;

S12 check_s12(int32_t x, S12 s);

#if !defined(CALLER) || defined(CALLEE)
S12 check_s12(int32_t x, S12 s) {
    if (x != 11 || s.a != 22 || s.b != 33 || s.c != 44) {
        fprintf(stderr, "FAIL: x=%d s=(%d, %d, %d) expected=(11, 22, 33, 44)\n",
                x, s.a, s.b, s.c);
        exit(1);
    }
    return (S12){55, 66, 77};
}
#endif

#if !defined(CALLEE) || defined(CALLER)
int main(void) {
    S12 r = check_s12(11, (S12){22, 33, 44});
    if (r.a != 55 || r.b != 66 || r.c != 77) {
        fprintf(stderr, "FAIL: ret=(%d, %d, %d) expected=(55, 66, 77)\n", r.a, r.b, r.c);
        return 2;
    }
    printf("OK\n");
    return 0;
}
#endif
