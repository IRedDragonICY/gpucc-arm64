// FLAGS: -std=c23
// C23 digit separators (') in decimal, hex, binary, octal, floating-point, and #if expressions.

#if 1'000'000 != 1000000
#error "Digit separator failed in #if"
#endif

#if 0xDE'AD != 0xDEAD
#error "Hex digit separator failed in #if"
#endif

#if 0b1111'0000 != 240
#error "Binary digit separator failed in #if"
#endif

int main(void) {
    int dec = 1'000'000;
    unsigned int hex = 0xDEAD'BEEFu;
    unsigned int bin = 0b1111'0000'1010'0101u;
    int oct = 07'55;
    double flt1 = 3.141'592;
    double flt2 = 1.5e1'0;
    double hexflt = 0x1'0p4; // 16 * 16 = 256.0
    char ch = 'a';
    const char *str = "1'2'3";

    if (dec != 1000000) return 1;
    if (hex != 0xDEADBEEFu) return 2;
    if (bin != 0xF0A5u) return 3;
    if (oct != 0755) return 4;
    if (flt1 < 3.141591 || flt1 > 3.141593) return 5;
    if (flt2 != 1.5e10) return 6;
    if (hexflt != 256.0) return 7;
    if (ch != 97) return 8;
    if (str[1] != '\'' || str[3] != '\'') return 9;
    return 0;
}
