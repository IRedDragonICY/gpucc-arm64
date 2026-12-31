#include "reg.h"

extern const struct RegEntry __start_my_reg_tab[];
extern const struct RegEntry __stop_my_reg_tab[];

int main(void) {
    int count = 0;
    int id_sum = 0;
    int val_sum = 0;
    for (const struct RegEntry *p = __start_my_reg_tab; p < __stop_my_reg_tab; p++) {
        count++;
        id_sum += p->id;
        val_sum += p->val;
    }
    if (count != 3) return 1;
    if (id_sum != 6) return 2;
    if (val_sum != 600) return 3;
    return 0;
}
