#include "fs_exit.h"

extern char __abs_after_rodata[];
extern char __data_vma[];
extern char __data_lma[];
extern char __data_size[];
extern long data_words[4];

void _start(void) {
    uintptr_t abs_m = (uintptr_t)__abs_after_rodata;
    uintptr_t vma = (uintptr_t)__data_vma;
    uintptr_t lma = (uintptr_t)__data_lma;
    uintptr_t sz = (uintptr_t)__data_size;

    if (abs_m <= 0x400000UL) fs_exit(1);
    if (vma != 0x600000UL) fs_exit(2);
    if (lma == vma) fs_exit(3);
    if (lma < 0x400000UL || lma >= 0x600000UL) fs_exit(4);
    if (sz < 32UL) fs_exit(5);
    if (data_words[0] != 101L || data_words[3] != 404L) fs_exit(6);
    fs_exit(0);
}
