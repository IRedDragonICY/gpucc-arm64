#include <stdint.h>

extern int real_func(int x);
extern int alias_func(int x);
extern int real_var;
extern int alias_var;
extern int use_aliases(int x);

int main(void) {
    int (*volatile p_real)(int) = real_func;
    int (*volatile p_alias)(int) = alias_func;
    int *volatile v_real = &real_var;
    int *volatile v_alias = &alias_var;
    if ((uintptr_t)p_real != (uintptr_t)p_alias) return 1;
    if ((uintptr_t)v_real != (uintptr_t)v_alias) return 2;
    if (use_aliases(10) != 37) return 3;
    if (real_var != 1437) return 4;
    return 0;
}
