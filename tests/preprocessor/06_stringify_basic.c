static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 6.10.3.2: Basic '#' stringification including empty argument */
#define STR(x) #x

int main(void) {
    if (!str_eq(STR(hello), "hello")) return 1;
    if (!str_eq(STR(12345), "12345")) return 2;
    if (!str_eq(STR(a + b * c), "a + b * c")) return 3;
    if (!str_eq(STR(), "")) return 4;
    if (!str_eq(STR(   ), "")) return 5;
    return 0;
}
