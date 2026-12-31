// CATEGORY: syntax
int f(int *p) {
    return p[0; // expected-error {{expected '\]'}}
}
