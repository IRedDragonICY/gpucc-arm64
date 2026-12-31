// CATEGORY: types
void *f(void *p) {
    return p + 1; // expected-error@:14 {{pointer of type 'void \*' used in arithmetic|arithmetic on a pointer to void}}
}
