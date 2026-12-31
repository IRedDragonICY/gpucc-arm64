// CATEGORY: lvalues_const
void f(void) {
    int a[4] = {0};
    int b[4] = {1};
    a = b; // expected-error {{assignment to expression with array type|array type 'int\[4\]' is not assignable}}
}
