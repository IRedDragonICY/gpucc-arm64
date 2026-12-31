// CATEGORY: control_flow
struct S { int x; };
int f(struct S s) {
    switch (s) { // expected-error@:5|13 {{switch quantity not an integer|statement requires expression of integer type}}
    default:
        return 0;
    }
}
