// CATEGORY: lvalues_const
const int G = 7;
void f(void) {
    G = 8; // expected-error@:7 {{assignment of read-only variable|cannot assign to variable 'G' with const-qualified type}}
}
