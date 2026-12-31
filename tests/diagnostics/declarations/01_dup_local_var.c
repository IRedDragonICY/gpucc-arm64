// CATEGORY: declarations
void f(void) {
    int x = 1;
    int x = 2; // expected-error {{redefinition of 'x'}}
}
