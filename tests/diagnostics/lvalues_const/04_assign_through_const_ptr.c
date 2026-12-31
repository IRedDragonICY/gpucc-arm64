// CATEGORY: lvalues_const
void f(const int *p) {
    *p = 5; // expected-error {{assignment of read-only location|read-only variable is not assignable}}
}
