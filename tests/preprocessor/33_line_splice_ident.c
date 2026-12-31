static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 5.1.1.2: Backslash-newline line splicing mid-ident, mid-op, mid-directive */
#def\
ine SPLICED_VAL 4\
2

#define MULTI_LINE(a, b) \
    ((a) + \
     (b))

int main(void) {
    int my_\
var = SPLICED_VAL;
    my_var +\
= 8;
    const char *s = "hel\
lo";
    if (my_var != 50) return 1;
    if (MULTI_LINE(19, 23) != 42) return 2;
    if (!str_eq(s, "hello")) return 3;
    return 0;
}
