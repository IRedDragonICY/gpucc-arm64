// FLAGS: -std=c23
// C23 u8'A' character constant (unsigned char) and u8"..." UTF-8 string literal.

int main(void) {
    if (_Generic(u8'A', unsigned char: 1, char: 2, int: 3, default: 0) != 1) return 1;
    if (u8'A' != 65u) return 2;
    if (sizeof(u8'A') != 1) return 3;

#if !(defined(__clang__) && __clang_major__ < 19)
    // C23 N2653: u8"..." has element type unsigned char (Clang 18 still uses char unless -fchar8_t)
    if (_Generic(u8"abc"[0], unsigned char: 1, char: 2, default: 0) != 1) return 4;
#endif
    const unsigned char s[] = u8"hi\u00E9";
    if (sizeof(s) != 5) return 5;
    if (s[0] != 'h' || s[1] != 'i' || s[2] != 0xC3 || s[3] != 0xA9 || s[4] != 0) return 6;
    return 0;
}
