// CATEGORY: types
void f(int *p, double *q) {
    p = q; // expected-error {{incompatible pointer type}}
}
