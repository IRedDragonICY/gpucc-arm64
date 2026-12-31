/* C99 6.10.1: #if ternary '?:' and short-circuit '&&'/'||' guarding div-by-zero */
#if (0 && (1 / 0))
#define OK_AND 0
#else
#define OK_AND 1
#endif

#if (1 || (1 / 0))
#define OK_OR 1
#else
#define OK_OR 0
#endif

#if (1 ? 42 : (1 / 0)) == 42 && (0 ? (1 / 0) : 99) == 99
#define OK_TERN 1
#else
#define OK_TERN 0
#endif

#if (0 ? 1 : (1 ? (0 ? 2 : 77) : 3)) == 77
#define OK_NEST_TERN 1
#else
#define OK_NEST_TERN 0
#endif

int main(void) {
    if (!OK_AND) return 1;
    if (!OK_OR) return 2;
    if (!OK_TERN) return 3;
    if (!OK_NEST_TERN) return 4;
    return 0;
}
