// CATEGORY: types
int f(void) {
    return; // expected-error@:5 {{'return' with no value|non-void function 'f' should return a value}}
}
