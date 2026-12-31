static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 6.10.3.4: Two-level STR(CAT(a, b)) and rescanning pasted macro names */
#define STR1(x) #x
#define STR(x) STR1(x)
#define CAT1(a, b) a ## b
#define CAT(a, b) CAT1(a, b)

#define PREFIX foo
#define SUFFIX bar
#define foobar 1234
#define ADD_ONE(x) ((x) + 1)
#define MAKE_CALL(a, b, v) CAT(a, b)(v)

int main(void) {
    if (!str_eq(STR(CAT(PREFIX, SUFFIX)), "1234")) return 1;
    if (!str_eq(STR(CAT1(PREFIX, SUFFIX)), "PREFIXSUFFIX")) return 2;
    if (CAT(PREFIX, SUFFIX) != 1234) return 3;
    if (MAKE_CALL(ADD_, ONE, 41) != 42) return 4;
    return 0;
}
