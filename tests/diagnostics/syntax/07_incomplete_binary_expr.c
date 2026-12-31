// CATEGORY: syntax
int f(void) {
    int x = 1 + ; // expected-error {{expected expression}}
    return x;
}
