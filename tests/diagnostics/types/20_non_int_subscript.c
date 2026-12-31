// CATEGORY: types
int f(int *p, double d) {
    return p[d]; // expected-error@:13-14 {{array subscript is not an integer}}
}
