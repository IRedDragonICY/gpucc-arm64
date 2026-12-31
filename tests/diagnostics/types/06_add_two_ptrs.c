// CATEGORY: types
int *f(int *p, int *q) {
    return p + q; // expected-error {{invalid operands to binary (\+|expression)}}
}
