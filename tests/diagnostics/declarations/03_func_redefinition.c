// CATEGORY: declarations
int f(void) {
    return 1;
}
int f(void) { // expected-error {{redefinition of 'f'}}
    return 2;
}
