/* C99 6.10.1: #if bitwise, logical, relational operators & precedence */
#if ((0xF0 & 0x3C) == 0x30) && ((0xF0 | 0x0F) == 0xFF) && ((0xAA ^ 0x55) == 0xFF)
#define OK_BIT 1
#else
#define OK_BIT 0
#endif

#if ((~0ULL) == 0xFFFFFFFFFFFFFFFFULL) && (!0 == 1) && (!42 == 0)
#define OK_UNARY 1
#else
#define OK_UNARY 0
#endif

#if (1 + 2 * 3 == 7) && ((1 << 2 + 1) == 8) && (1 == 1 || 0 && 1)
#define OK_PREC 1
#else
#define OK_PREC 0
#endif

#if (5 > 3) && (3 >= 3) && (2 < 4) && (4 <= 4) && (7 != 8)
#define OK_REL 1
#else
#define OK_REL 0
#endif

int main(void) {
    if (!OK_BIT) return 1;
    if (!OK_UNARY) return 2;
    if (!OK_PREC) return 3;
    if (!OK_REL) return 4;
    return 0;
}
