#include "fs_exit.h"

extern char opt_sym_undef[];
extern int opt_sym_def;

void _start(void) {
    if ((uintptr_t)opt_sym_undef != 0x1234UL) fs_exit(1);
    if ((uintptr_t)&opt_sym_def == 0x9999UL) fs_exit(2);
    if (opt_sym_def != 777) fs_exit(3);
    fs_exit(0);
}
