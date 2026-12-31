// CATEGORY: types
void f(void) {
    return 1; // expected-error {{'return' with a value, in function returning void|void function 'f' should not return a value}}
}
