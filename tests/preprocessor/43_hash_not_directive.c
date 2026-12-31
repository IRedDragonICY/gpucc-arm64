static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 6.10.3: '#' in object-like macro is an ordinary punctuator token */
#define HASH #
#define HASH_TAG #tag
#define STR1(x) #x
#define STR(x) STR1(x)

int main(void) {
    if (!str_eq(STR(HASH), "#")) return 1;
    if (!str_eq(STR(HASH_TAG), "#tag")) return 2;
    return 0;
}
