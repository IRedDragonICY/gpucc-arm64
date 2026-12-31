// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
int f(void) {
    constexpr int x = 1;
    x = 2; // expected-error@:5|7 {{assignment of read-only|cannot assign to variable|undeclared identifier 'x'}}
    return x;
}
