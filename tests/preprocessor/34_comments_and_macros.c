static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == *b;
}
/* C99 5.1.1.2: Block and line comments become single spaces, not token paste */
#define A 10 /* inline block comment */ + 5 // trailing line comment
#define B /* leading comment */ 27
#define C "/* not a comment */ // also not"

int main(void) {
    int x = A + B; /* 15 + 27 = 42 */
    int y = 100/*comment*/-/*comment*/58; /* 42 */
    if (x != 42) return 1;
    if (y != 42) return 2;
    if (!str_eq(C, "/* not a comment */ // also not")) return 3;
    return 0;
}
