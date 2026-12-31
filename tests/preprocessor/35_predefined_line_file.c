static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 6.10.8 / 6.10.4: __LINE__, __FILE__, __STDC__, and #line directive */
int main(void) {
    int l1 = __LINE__;
    int l2 = __LINE__;
    if (l2 != l1 + 1) return 1;
#line 500 "virtual_file.c"
    int l3 = __LINE__;
    const char *f3 = __FILE__;
    if (l3 != 500) return 2;
    if (!str_eq(f3, "virtual_file.c")) return 3;
#ifndef __STDC__
    return 4;
#endif
    return 0;
}
