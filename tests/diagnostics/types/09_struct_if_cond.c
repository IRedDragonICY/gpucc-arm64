// CATEGORY: types
struct S { int x; };
int f(struct S s) {
    if (s) { // expected-error {{used struct type value where scalar is required|statement requires expression of scalar type}}
        return 1;
    }
    return 0;
}
