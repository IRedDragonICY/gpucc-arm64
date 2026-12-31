/* C99 6.10.3.3: Placemarker tokens when pasting with empty arguments */
#define PASTE(a, b) a ## b
#define PASTE3(a, b, c) a ## b ## c

int main(void) {
    int alpha = 11;
    int beta = 22;
    int r1 = PASTE(alpha, );          /* alpha */
    int r2 = PASTE(, beta);           /* beta */
    int r3 = 99 PASTE(, );            /* 99 */
    int r4 = PASTE3(, alpha, );       /* alpha */
    int r5 = PASTE3(al, , pha);       /* alpha */
    if (r1 != 11) return 1;
    if (r2 != 22) return 2;
    if (r3 != 99) return 3;
    if (r4 != 11) return 4;
    if (r5 != 11) return 5;
    return 0;
}
