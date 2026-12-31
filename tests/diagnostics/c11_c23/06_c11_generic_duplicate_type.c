// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
int f(void) {
    return _Generic(1, int: 1, signed int: 2); // expected-error@:32-42 {{two compatible types|compatible with previously specified type}}
}
