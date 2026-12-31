extern int call_optional(void);
__attribute__((weak)) extern int opt_hook(int x);

int main(void) {
    if ((void *)opt_hook != (void *)0) return 1;
    if (call_optional() != 0) return 2;
    return 0;
}
