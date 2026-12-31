// FLAGS: -std=c23
// Digit separators combined with binary/hex suffixes, macro expansion, and stringification.

#include <string.h>

#define STR_INNER(x) #x
#define STR(x) STR_INNER(x)
#define MILLION 1'000'000
#define MASK_VAL 0b1010'0101'1111'0000ULL

int main(void) {
    unsigned long long v = MILLION + MASK_VAL;
    if (v != (1000000ULL + 0xA5F0ULL)) return 1;

    const char *s = STR(1'000);
    if (strcmp(s, "1'000") != 0) return 2;

    long long big = 9'223'372'036'854'775'807LL;
    if (big != 9223372036854775807LL) return 3;
    return 0;
}
