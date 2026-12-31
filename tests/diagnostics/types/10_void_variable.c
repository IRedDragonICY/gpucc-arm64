// CATEGORY: types
void f(void) {
    void x; // expected-error {{variable or field 'x' declared void|variable has incomplete type 'void'}}
}
