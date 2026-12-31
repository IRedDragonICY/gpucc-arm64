__attribute__((weak)) extern int opt_hook(int x);
__attribute__((weak)) extern int opt_data;

int call_optional(void) {
    int sum = 0;
    if (opt_hook) {
        sum += opt_hook(42);
    }
    if (&opt_data) {
        sum += opt_data;
    }
    return sum;
}
