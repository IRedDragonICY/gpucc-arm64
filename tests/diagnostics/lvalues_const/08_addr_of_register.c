// CATEGORY: lvalues_const
int *f(void) {
    register int r = 0;
    return &r; // expected-error {{address of register variable}}
}
