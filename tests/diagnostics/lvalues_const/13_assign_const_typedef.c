// CATEGORY: lvalues_const
typedef const int ci_t;
void f(void) {
    ci_t v = 1;
    v = 2; // expected-error@:7 {{assignment of read-only variable|cannot assign to variable 'v' with const-qualified type}}
}
