/* C99 6.10.1: #if character constants and escape sequences */
#if 'A' == 65 && 'a' == 97 && ('z' - 'a') == 25
#define OK_ASCII 1
#else
#define OK_ASCII 0
#endif

#if '\n' == 10 && '\t' == 9 && '\0' == 0 && '\\' == 92 && '\'' == 39
#define OK_ESC 1
#else
#define OK_ESC 0
#endif

#if '\x41' == 'A' && '\101' == 'A' && '\x0a' == '\n'
#define OK_HEXOCT 1
#else
#define OK_HEXOCT 0
#endif

int main(void) {
    if (!OK_ASCII) return 1;
    if (!OK_ESC) return 2;
    if (!OK_HEXOCT) return 3;
    return 0;
}
