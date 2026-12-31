// FLAGS: -std=c99 -pedantic-errors
// Positive guard: valid C99 preprocessor directives, #line, variadic macros, ## and #

#define STR_IMPL(x) #x
#define STR(x) STR_IMPL(x)
#define CAT_IMPL(a, b) a ## b
#define CAT(a, b) CAT_IMPL(a, b)
#define PICK_FIRST(a, ...) (a)
#define MAYBE_EMPTY(prefix, opt) (prefix opt)

static int helper_sum(int a, int b) {
    return a + b;
}

#define CALL_SUM(...) helper_sum(__VA_ARGS__)

#line 100 "virt.c"
int test_pp_and_line(void) {
    int CAT(var_, 42) = PICK_FIRST(10, 20, 30);
    int v = MAYBE_EMPTY(var_42, );
    const char *s = STR(hello_world);
    return CALL_SUM(v, (int)s[0]);
}
