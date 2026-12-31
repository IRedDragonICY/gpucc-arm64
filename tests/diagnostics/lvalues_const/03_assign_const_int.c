// CATEGORY: lvalues_const
void f(void) {
    const int x = 1;
    x = 2; // expected-error {{assignment of read-only variable|cannot assign to variable 'x' with const-qualified type}}
}
