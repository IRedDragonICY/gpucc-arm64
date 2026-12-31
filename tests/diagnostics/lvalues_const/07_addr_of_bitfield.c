// CATEGORY: lvalues_const
struct S {
    int bf : 3;
};
int *f(struct S *s) {
    return &s->bf; // expected-error {{cannot take address of bit-field|address of bit-field requested}}
}
