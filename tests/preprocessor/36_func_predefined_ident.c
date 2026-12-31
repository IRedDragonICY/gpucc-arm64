static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 6.4.2.2: __func__ is a predefined identifier (NOT a macro) */
#ifdef __func__
#error "__func__ must not be a preprocessor macro"
#endif

static const char *helper_name(void) {
    return __func__;
}

int main(void) {
    if (!str_eq(__func__, "main")) return 1;
    if (!str_eq(helper_name(), "helper_name")) return 2;
    return 0;
}
