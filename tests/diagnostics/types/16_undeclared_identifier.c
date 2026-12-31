// CATEGORY: types
int f(void) {
    return not_declared; // expected-error@:12 {{undeclared|use of undeclared identifier}}
}
