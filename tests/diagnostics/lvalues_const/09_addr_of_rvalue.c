// CATEGORY: lvalues_const
int *f(int a) {
    return &(a + 1); // expected-error {{lvalue required as unary '&' operand|cannot take the address of an rvalue}}
}
