/* C99 6.10.1: Unknown identifiers in #if evaluate to 0 after macro expansion */
#define KNOWN_THREE 3
#define EXPR_MACRO (KNOWN_THREE + UNKNOWN_ALPHA * 100)

#if UNKNOWN_ONE == 0 && !UNKNOWN_TWO && (UNKNOWN_THREE + 5 == 5)
#define OK_UNK1 1
#else
#define OK_UNK1 0
#endif

#if EXPR_MACRO == 3
#define OK_UNK2 1
#else
#define OK_UNK2 0
#endif

#if (UNKNOWN_A ? 10 : 20) == 20
#define OK_UNK3 1
#else
#define OK_UNK3 0
#endif

int main(void) {
    if (!OK_UNK1) return 1;
    if (!OK_UNK2) return 2;
    if (!OK_UNK3) return 3;
    return 0;
}
