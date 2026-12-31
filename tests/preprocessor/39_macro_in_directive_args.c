/* C99 6.10.1 & 6.10.4: Macros expanding inside #if and #line directives */
#define COND_EXPR (6 * 7 == 42)
#define TARGET_LINE 900

#if COND_EXPR
#define GOT_COND 1
#else
#define GOT_COND 0
#endif

int main(void) {
    if (!GOT_COND) return 1;
#line TARGET_LINE
    int ln = __LINE__;
    if (ln != 900) return 2;
    return 0;
}
