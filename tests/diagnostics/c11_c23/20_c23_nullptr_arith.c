// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
void f(void) {
    (void)(nullptr + 1); // expected-error@:12-22 {{invalid operands to binary}}
}
