#include <stdint.h>

extern int comm_shared;
extern int comm_to_strong;
extern void c1_write(int v);
extern int c2_read(void);

int main(void) {
    if (comm_shared != 0) return 1;
    if (((uintptr_t)&comm_shared % 64) != 0) return 2;
    if (comm_to_strong != 4242) return 3;
    c1_write(909);
    if (c2_read() != 909) return 4;
    return 0;
}
