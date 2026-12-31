#include "fs_exit.h"

extern const int __start_ksymtab[];
extern const int __stop_ksymtab[];

void _start(void) {
    int n = (int)(__stop_ksymtab - __start_ksymtab);
    if (n != 4) fs_exit(1);
    /* Lexicographical order: alpha(10), beta(20), mid(30), zeta(40) */
    if (__start_ksymtab[0] != 10) fs_exit(2);
    if (__start_ksymtab[1] != 20) fs_exit(3);
    if (__start_ksymtab[2] != 30) fs_exit(4);
    if (__start_ksymtab[3] != 40) fs_exit(5);
    fs_exit(0);
}
