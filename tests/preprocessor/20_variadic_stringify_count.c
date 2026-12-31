static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 6.10.3: Stringifying __VA_ARGS__ and variadic argument counting */
#define STR_VA(...) #__VA_ARGS__
#define NARGS_IMPL(_1, _2, _3, _4, _5, N, ...) N
#define NARGS(...) NARGS_IMPL(__VA_ARGS__, 5, 4, 3, 2, 1, 0)

int main(void) {
    if (!str_eq(STR_VA(a, b, c), "a, b, c")) return 1;
    if (!str_eq(STR_VA(1 + 2, 3), "1 + 2, 3")) return 2;
    if (NARGS(x) != 1) return 3;
    if (NARGS(x, y) != 2) return 4;
    if (NARGS(a, b, c, d, e) != 5) return 5;
    return 0;
}
