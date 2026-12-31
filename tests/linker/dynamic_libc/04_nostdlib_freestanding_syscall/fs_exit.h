#ifndef FREESTANDING_EXIT_H
#define FREESTANDING_EXIT_H

#include <stdint.h>

static inline void fs_exit(int code) {
    register long rax __asm__("rax") = 231; /* SYS_exit_group */
    register long rdi __asm__("rdi") = (long)code;
    __asm__ volatile("syscall" : : "r"(rax), "r"(rdi) : "rcx", "r11", "memory");
    for (;;) {}
}

#endif
