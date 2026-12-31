#include "fs_exit.h"

extern const int __init_tab_start[];
extern const int __init_tab_end[];

void _start(void) {
    int n = (int)(__init_tab_end - __init_tab_start);
    if (n != 3) fs_exit(1);
    if (__init_tab_start[0] != 10) fs_exit(2);
    if (__init_tab_start[1] != 20) fs_exit(3);
    if (__init_tab_start[2] != 30) fs_exit(4);
    fs_exit(0);
}
