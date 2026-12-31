// CATEGORY: types
int f(void) {
    return mystery_func(1, 2); // expected-error@:12 {{implicit declaration of function|call to undeclared function}}
}
