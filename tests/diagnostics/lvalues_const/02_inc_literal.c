// CATEGORY: lvalues_const
int f(void) {
    return ++42; // expected-error {{lvalue required as increment operand|expression is not assignable}}
}
