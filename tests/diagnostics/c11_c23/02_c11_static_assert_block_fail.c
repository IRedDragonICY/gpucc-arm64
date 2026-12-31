// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
void f(void) {
    _Static_assert(1 + 1 == 3, "block bad math"); // expected-error@:5-20 {{static assertion failed.*block bad math}}
}
