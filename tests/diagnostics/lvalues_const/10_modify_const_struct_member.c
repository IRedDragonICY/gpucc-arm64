// CATEGORY: lvalues_const
struct S {
    int x;
};
void f(const struct S s) {
    s.x = 1; // expected-error {{assignment of member 'x' in read-only object|cannot assign to variable 's' with const-qualified type}}
}
