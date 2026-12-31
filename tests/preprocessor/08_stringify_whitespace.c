static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 6.10.3.2: '#' whitespace collapsing outside literals, preserving inside */
#define STR(x) #x

int main(void) {
    const char *s1 = STR(   alpha    beta   gamma   );
    const char *s2 = STR(foo/*comment*/bar);
    const char *s3 = STR(
        line1
        line2
    );
    const char *s4 = STR("a   b"   "c   d");
    if (!str_eq(s1, "alpha beta gamma")) return 1;
    if (!str_eq(s2, "foo bar")) return 2;
    if (!str_eq(s3, "line1 line2")) return 3;
    if (!str_eq(s4, "\"a   b\" \"c   d\"")) return 4;
    return 0;
}
