// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
void f(void) {
    _Atomic(void) x; // expected-error@:5|19 {{_Atomic.*incomplete type 'void'|declared void|_Atomic.*void}}
}
