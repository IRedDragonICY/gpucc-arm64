// CATEGORY: lvalues_const
void f(const int p) {
    p = 3; // expected-error@:7 {{assignment of read-only parameter|cannot assign to variable 'p' with const-qualified type}}
}
