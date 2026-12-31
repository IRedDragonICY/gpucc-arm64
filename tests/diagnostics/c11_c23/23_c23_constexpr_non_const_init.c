// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
int f(int y) {
    constexpr int x = y; // expected-error@:5|23 {{initializer.*not constant|undeclared identifier 'constexpr'}}
    return x;
}
