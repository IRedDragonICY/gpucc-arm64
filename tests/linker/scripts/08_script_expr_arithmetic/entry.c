#include "fs_exit.h"

int anchor_sym = 1;
extern char expr_arith[], expr_bits[], expr_align[], expr_def1[], expr_def0[];

void _start(void) {
    if ((uintptr_t)expr_arith != 90UL) fs_exit(1);
    if ((uintptr_t)expr_bits != 0x130UL) fs_exit(2);
    if ((uintptr_t)expr_align != 0x1100UL) fs_exit(3);
    if ((uintptr_t)expr_def1 != 111UL) fs_exit(4);
    if ((uintptr_t)expr_def0 != 333UL) fs_exit(5);
    fs_exit(0);
}
