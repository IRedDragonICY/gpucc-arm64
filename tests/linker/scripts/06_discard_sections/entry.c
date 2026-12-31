#include "fs_exit.h"

extern int kept_fn(int x);

void _start(void) {
    fs_exit(kept_fn(3) == 10 ? 0 : 1);
}
