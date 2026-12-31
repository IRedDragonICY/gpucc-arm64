// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
int f(void) {
    return _Generic(1, default: 1, default: 2); // expected-error@:36-42 {{duplicate.*default}}
}
