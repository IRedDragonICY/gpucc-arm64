/* C99 6.10.3.3: '##' pasting multi-character C punctuators */
#define OP(a, b) a ## b

struct Box { int val; };

int main(void) {
    int x = 10;
    x OP(+, =) 5;             /* += -> 15 */
    int y = 1 OP(<, <) 4;     /* << -> 16 */
    struct Box b = { 77 };
    struct Box *p = &b;
    int z = p OP(-, >) val;   /* -> -> 77 */
    int ok = (x OP(<, =) y) OP(&, &) (z OP(==, ) 77);
    if (x != 15) return 1;
    if (y != 16) return 2;
    if (z != 77) return 3;
    if (!ok) return 4;
    return 0;
}
