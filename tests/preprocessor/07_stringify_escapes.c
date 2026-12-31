static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 6.10.3.2: '#' escaping of quotes and backslashes in string/char literals */
#define STR(x) #x

int main(void) {
    if (!str_eq(STR("abc"), "\"abc\"")) return 1;
    if (!str_eq(STR("a\nb"), "\"a\\nb\"")) return 2;
    if (!str_eq(STR('x'), "'x'")) return 3;
    if (!str_eq(STR('\n'), "'\\n'")) return 4;
    if (!str_eq(STR("hi \"there\""), "\"hi \\\"there\\\"\"")) return 5;
    return 0;
}
