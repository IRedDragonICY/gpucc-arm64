// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
void f(void) {
    _Alignas(16) register int x = 0; // expected-error@:5-31 {{register}}
    (void)x;
}
