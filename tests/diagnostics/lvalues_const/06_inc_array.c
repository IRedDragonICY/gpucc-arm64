// CATEGORY: lvalues_const
void f(void) {
    int a[4] = {0};
    a++; // expected-error {{lvalue required as increment operand|cannot increment value of type 'int\[4\]'}}
}
