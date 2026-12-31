/* C99 6.10.3: Function-like macro parameter shadows object-like macro of same name */
#define x 999
#define y 888
#define F(x, y) ((x) * 10 + (y))

int main(void) {
    int a = F(4, 2);     /* 42, NOT 999*10+888 */
    int b = x;           /* 999 */
    int c = F(x, 1);     /* x expands in arg prescan -> 999*10 + 1 = 9991 */
    if (a != 42) return 1;
    if (b != 999) return 2;
    if (c != 9991) return 3;
    return 0;
}
