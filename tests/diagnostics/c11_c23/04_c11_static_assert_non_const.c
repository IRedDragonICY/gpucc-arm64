// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
void f(int non_const_var) {
    _Static_assert(non_const_var, "msg"); // expected-error@:5-20 {{not constant|not an integer constant|not an integral constant|constant expression}}
}
