// CATEGORY: types
int f(int x) {
    return x(); // expected-error {{called object .* is not a function}}
}
