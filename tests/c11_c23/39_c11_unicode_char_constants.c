// FLAGS: -std=c11
// Unicode character constants u'...', U'...', L'...' values and _Generic types.

#include <stddef.h>
#include <uchar.h>

int main(void) {
    char16_t c16a = u'A';
    char16_t c16b = u'\u03B1';
    char32_t c32a = U'A';
    char32_t c32b = U'\U0001F600';
    wchar_t wc = L'Z';

    if (c16a != 0x0041u) return 1;
    if (c16b != 0x03B1u) return 2;
    if (c32a != 0x00000041u) return 3;
    if (c32b != 0x0001F600u) return 4;
    if (wc != (wchar_t)'Z') return 5;

    if (_Generic(u'A', char16_t: 1, default: 0) != 1) return 6;
    if (_Generic(U'\U0001F600', char32_t: 1, default: 0) != 1) return 7;
    if (_Generic(L'Z', wchar_t: 1, default: 0) != 1) return 8;
    return 0;
}
