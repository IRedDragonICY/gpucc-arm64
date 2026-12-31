static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 6.10.3.1/2: Direct '#' inhibits argument expansion; two-level XSTR expands */
#define VAL 42
#define STR(x) #x
#define XSTR(x) STR(x)

int main(void) {
    if (!str_eq(STR(VAL), "VAL")) return 1;
    if (!str_eq(XSTR(VAL), "42")) return 2;
    return 0;
}
