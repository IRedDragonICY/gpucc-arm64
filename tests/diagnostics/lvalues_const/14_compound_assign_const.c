// CATEGORY: lvalues_const
void f(void) {
    const int v = 1;
    v += 4; // expected-error@:7 {{assignment of read-only variable|cannot assign to variable 'v' with const-qualified type}}
}
