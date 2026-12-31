// CATEGORY: types
double f(double a, double b) {
    return a & b; // expected-error {{invalid operands to binary &|invalid operands to binary expression}}
}
