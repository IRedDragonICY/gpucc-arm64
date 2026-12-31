/* C99 6.10.1: #if 64-bit signed/unsigned arithmetic, hex/octal, shifts */
#if (1LL << 40) == 1099511627776LL
#define OK_SHL 1
#else
#define OK_SHL 0
#endif

#if (0xFFFFFFFFFFFFFFFFULL + 1ULL) == 0ULL
#define OK_UWRAP 1
#else
#define OK_UWRAP 0
#endif

#if (-1 < 0) && (-1 < 1U ? 0 : 1)
#define OK_SIGN 1
#else
#define OK_SIGN 0
#endif

#if (0777 == 511) && (0x100 == 256) && ((1000 / 7) == 142) && ((1000 % 7) == 6)
#define OK_RADIX 1
#else
#define OK_RADIX 0
#endif

#if ((0x123456789ABCDEF0ULL >> 32) == 0x12345678ULL)
#define OK_SHR64 1
#else
#define OK_SHR64 0
#endif

int main(void) {
    if (!OK_SHL) return 1;
    if (!OK_UWRAP) return 2;
    if (!OK_SIGN) return 3;
    if (!OK_RADIX) return 4;
    if (!OK_SHR64) return 5;
    return 0;
}
