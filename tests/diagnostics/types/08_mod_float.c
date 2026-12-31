// CATEGORY: types
float f(float a, float b) {
    return a % b; // expected-error {{invalid operands to binary %|invalid operands to binary expression}}
}
