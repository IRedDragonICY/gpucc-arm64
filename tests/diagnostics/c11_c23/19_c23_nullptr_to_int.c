// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
int f(void) {
    int x = nullptr; // expected-error@:9-16 {{incompatible types|initializing 'int' with.*nullptr_t}}
    return x;
}
