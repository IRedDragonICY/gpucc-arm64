// CATEGORY: syntax
int g(int a, int b);
int f(void) {
    return g(1 2); // expected-error {{expected '\)'}}
}
