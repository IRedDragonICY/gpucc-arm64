#include <stdint.h>

extern int g_arr[12];
extern int *p_pos5;
extern int *const ro_pos9;
extern int *p_neg2;
extern int *const ro_neg1;

int main(void) {
    uintptr_t base = (uintptr_t)&g_arr[0];
    if ((uintptr_t)p_pos5 != base + 5 * sizeof(int)) return 1;
    if ((uintptr_t)ro_pos9 != base + 9 * sizeof(int)) return 2;
    if ((uintptr_t)p_neg2 + 2 * sizeof(int) != base) return 3;
    if ((uintptr_t)ro_neg1 + 1 * sizeof(int) != base) return 4;
    if (*p_pos5 != 60) return 5;
    if (*ro_pos9 != 100) return 6;
    int *rebased = (int *)((uintptr_t)p_neg2 + 5 * sizeof(int));
    if (*rebased != 40) return 7;
    return 0;
}
