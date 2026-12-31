// CATEGORY: types
struct S { int x; };
void f(void) {
    struct S s = (struct S)1; // expected-error@:18-28 {{conversion to non-scalar|used type .* where arithmetic or pointer type is required}}
    (void)s;
}
