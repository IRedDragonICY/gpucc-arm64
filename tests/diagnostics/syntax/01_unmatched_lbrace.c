// CATEGORY: syntax
int f(void) {
    int x = 1;
    return x;
// expected-error@5 {{expected declaration or statement at end of input|expected '\}'}}
