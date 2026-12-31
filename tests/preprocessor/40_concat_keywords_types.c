static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 6.10.3.3 & 5.1.1.2: Pasting keywords/types and string literal concatenation */
#define CAT(a, b) a ## b
#define GREET "hello"
#define TARGET "world"

CAT(str, uct) Pair {
    CAT(un, signed) int x;
    int y;
};

int main(void) {
    struct Pair p = { 30U, 12 };
    const char *msg = GREET " " TARGET "!";
    if (p.x + (unsigned)p.y != 42U) return 1;
    if (!str_eq(msg, "hello world!")) return 2;
    return 0;
}
