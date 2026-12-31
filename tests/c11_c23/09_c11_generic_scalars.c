// FLAGS: -std=c11
// _Generic scalar dispatch including distinct char / signed char / unsigned char.

#define TYPE_TAG(x) _Generic((x), \
    _Bool: 1, \
    char: 2, \
    signed char: 3, \
    unsigned char: 4, \
    short: 5, \
    unsigned short: 6, \
    int: 7, \
    unsigned int: 8, \
    long: 9, \
    unsigned long: 10, \
    long long: 11, \
    unsigned long long: 12, \
    float: 13, \
    double: 14, \
    long double: 15, \
    default: 0)

int main(void) {
    _Bool b = 1;
    char c = 'A';
    signed char sc = -1;
    unsigned char uc = 255;
    short s = -2;
    unsigned short us = 2;
    int i = -3;
    unsigned int ui = 3u;
    long l = -4L;
    unsigned long ul = 4UL;
    long long ll = -5LL;
    unsigned long long ull = 5ULL;
    float f = 1.5f;
    double d = 2.5;
    long double ld = 3.5L;

    if (TYPE_TAG(b) != 1) return 1;
    if (TYPE_TAG(c) != 2) return 2;
    if (TYPE_TAG(sc) != 3) return 3;
    if (TYPE_TAG(uc) != 4) return 4;
    if (TYPE_TAG(s) != 5) return 5;
    if (TYPE_TAG(us) != 6) return 6;
    if (TYPE_TAG(i) != 7) return 7;
    if (TYPE_TAG(ui) != 8) return 8;
    if (TYPE_TAG(l) != 9) return 9;
    if (TYPE_TAG(ul) != 10) return 10;
    if (TYPE_TAG(ll) != 11) return 11;
    if (TYPE_TAG(ull) != 12) return 12;
    if (TYPE_TAG(f) != 13) return 13;
    if (TYPE_TAG(d) != 14) return 14;
    if (TYPE_TAG(ld) != 15) return 15;
    if (TYPE_TAG('x') != 7) return 16; // character constant in C11 has type int
    return 0;
}
