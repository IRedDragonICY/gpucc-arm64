// CATEGORY: types
int test_bad_deref(int x) {
    return *x; // expected-error {{indirection requires pointer|invalid type argument of unary '\*'}}
}
