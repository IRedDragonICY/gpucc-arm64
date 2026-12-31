// FLAGS: -std=c11
// <uchar.h>, u"..." UTF-16 (including surrogate pairs), U"..." UTF-32, L"..." wide strings, concat.

#include <stddef.h>
#include <uchar.h>

_Static_assert(sizeof(char16_t) == 2, "char16_t is 2 bytes");
_Static_assert(sizeof(char32_t) == 4, "char32_t is 4 bytes");

int main(void) {
    // UTF-16 BMP
    const char16_t u16[] = u"A\u00E9\u4E2D";
    if (sizeof(u16) != 4 * sizeof(char16_t)) return 1;
    if (u16[0] != 0x0041 || u16[1] != 0x00E9 || u16[2] != 0x4E2D || u16[3] != 0) return 2;

    // UTF-16 surrogate pair for U+1F600 -> 0xD83D, 0xDE00, 0x0000
    const char16_t sur[] = u"\U0001F600";
    if (sizeof(sur) != 3 * sizeof(char16_t)) return 3;
    if (sur[0] != 0xD83D || sur[1] != 0xDE00 || sur[2] != 0x0000) return 4;

    // UTF-32
    const char32_t u32[] = U"A\u00E9\U0001F600";
    if (sizeof(u32) != 4 * sizeof(char32_t)) return 5;
    if (u32[0] != 0x41u || u32[1] != 0xE9u || u32[2] != 0x0001F600u || u32[3] != 0u) return 6;

    // Wide string L"..."
    const wchar_t ws[] = L"XY";
    if (sizeof(ws) != 3 * sizeof(wchar_t)) return 7;
    if (ws[0] != L'X' || ws[1] != L'Y' || ws[2] != 0) return 8;

    // Adjacent string literal concatenation
    const char16_t c16[] = u"Hi" "!";
    if (sizeof(c16) != 4 * sizeof(char16_t)) return 9;
    if (c16[0] != 'H' || c16[1] != 'i' || c16[2] != '!' || c16[3] != 0) return 10;

    const char32_t c32[] = "P" U"Q";
    if (sizeof(c32) != 3 * sizeof(char32_t)) return 11;
    if (c32[0] != 'P' || c32[1] != 'Q' || c32[2] != 0) return 12;
    return 0;
}
