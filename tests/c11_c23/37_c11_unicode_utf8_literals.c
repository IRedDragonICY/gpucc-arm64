// FLAGS: -std=c11
// u8"..." UTF-8 string literals: 1/2/3/4-byte UTF-8 encodings, sizeof, and adjacent concatenation.

int main(void) {
    const char ascii[] = u8"hello";
    if (sizeof(ascii) != 6) return 1;
    if (ascii[0] != 'h' || ascii[4] != 'o' || ascii[5] != '\0') return 2;

    // U+00E9 ('e' acute) -> 0xC3 0xA9
    const char s2[] = u8"\u00E9";
    if (sizeof(s2) != 3) return 3;
    if ((unsigned char)s2[0] != 0xC3 || (unsigned char)s2[1] != 0xA9 || s2[2] != 0) return 4;

    // U+4E2D (CJK) -> 0xE4 0xB8 0xAD
    const char s3[] = u8"\u4E2D";
    if (sizeof(s3) != 4) return 5;
    if ((unsigned char)s3[0] != 0xE4 || (unsigned char)s3[1] != 0xB8 ||
        (unsigned char)s3[2] != 0xAD || s3[3] != 0) return 6;

    // U+1F600 (emoji) -> 0xF0 0x9F 0x98 0x80
    const char s4[] = u8"\U0001F600";
    if (sizeof(s4) != 5) return 7;
    if ((unsigned char)s4[0] != 0xF0 || (unsigned char)s4[1] != 0x9F ||
        (unsigned char)s4[2] != 0x98 || (unsigned char)s4[3] != 0x80 || s4[4] != 0) return 8;

    // Adjacent literal concatenation
    const char cat[] = u8"ab" "cd" u8"\u00E9";
    if (sizeof(cat) != 7) return 9;
    if (cat[0] != 'a' || cat[3] != 'd' ||
        (unsigned char)cat[4] != 0xC3 || (unsigned char)cat[5] != 0xA9 || cat[6] != 0) return 10;
    return 0;
}
