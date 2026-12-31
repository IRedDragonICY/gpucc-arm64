// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
int f(void) {
    return _Generic(1.5, int: 1, char: 2); // expected-error@:12-21 {{not compatible with any (generic )?association}}
}
