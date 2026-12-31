// CATEGORY: types
void g(void);
int f(void) {
    if (g()) { // expected-error {{void value not ignored|statement requires expression of scalar type}}
        return 1;
    }
    return 0;
}
