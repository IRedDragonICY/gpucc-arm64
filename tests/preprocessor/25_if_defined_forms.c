/* C99 6.10.1: defined(X), defined X, !defined(Y), empty and zero macros */
#define DEF_ZERO 0
#define DEF_EMPTY
#define DEF_ONE 1

#if defined(DEF_ZERO) && defined DEF_ZERO && defined(DEF_EMPTY) && defined DEF_EMPTY
#define OK_DEF1 1
#else
#define OK_DEF1 0
#endif

#if !defined(NOT_DEFINED_XYZ) && !defined NOT_DEFINED_XYZ && defined(DEF_ONE)
#define OK_DEF2 1
#else
#define OK_DEF2 0
#endif

#if defined(DEF_ZERO) && !DEF_ZERO
#define OK_DEF3 1
#else
#define OK_DEF3 0
#endif

int main(void) {
    if (!OK_DEF1) return 1;
    if (!OK_DEF2) return 2;
    if (!OK_DEF3) return 3;
    return 0;
}
