// CATEGORY: lvalues_const
void f(int a, int b) {
    (a + b) = 1; // expected-error {{lvalue required as left operand|expression is not assignable}}
}
