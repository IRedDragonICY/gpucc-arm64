// CATEGORY: types
long f(int *a, double *b) {
    return a - b; // expected-error@:14 {{invalid operands to binary|not pointers to compatible types}}
}
