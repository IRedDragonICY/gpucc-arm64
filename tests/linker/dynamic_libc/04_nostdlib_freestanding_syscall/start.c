#include "fs_exit.h"

extern int compute_answer(int a, int b);

void _start(void) {
    int code = compute_answer(6, 7);
    fs_exit(code);
}
