// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
void f(void) {
    constexpr int x; // expected-error@:5 {{constexpr.*requires an initialized|undeclared identifier 'constexpr'}}
    (void)x;
}
