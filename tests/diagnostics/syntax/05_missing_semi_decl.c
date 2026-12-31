// CATEGORY: syntax
int f(void) {
    int x = 1 // expected-error@3|4 {{expected ',' or ';'|expected ';'}}
    return x;
}
