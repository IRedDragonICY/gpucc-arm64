// CATEGORY: types
int f(int x) {
    return x[0]; // expected-error {{subscripted value is neither array nor pointer|subscripted value is not an array}}
}
