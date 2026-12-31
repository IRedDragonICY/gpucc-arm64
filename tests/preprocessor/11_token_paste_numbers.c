/* C99 6.10.3.3: '##' pasting numeric tokens, hex prefixes, exponents, suffixes */
#define CAT(a, b) a ## b
#define CAT3(a, b, c) a ## b ## c

int main(void) {
    unsigned long long a = CAT(0x, 100);
    unsigned long long b = CAT(42, ULL);
    double d = CAT3(1e, +, 3);
    double d2 = CAT3(25e, -, 1);
    if (a != 256ULL) return 1;
    if (b != 42ULL) return 2;
    if (d != 1000.0) return 3;
    if (d2 != 2.5) return 4;
    return 0;
}
