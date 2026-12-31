// CATEGORY: syntax
int f(void) {
    return 1 // expected-error@3|4 {{expected ';'}}
}
