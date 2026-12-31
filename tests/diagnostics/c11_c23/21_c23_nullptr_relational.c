// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
int f(void) {
    return nullptr < nullptr; // expected-error@:12-22 {{invalid operands to binary}}
}
