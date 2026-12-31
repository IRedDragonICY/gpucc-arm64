// CATEGORY: types
struct Incomplete;
struct Incomplete *f(struct Incomplete *p) {
    return p + 1; // expected-error {{invalid use of undefined type|arithmetic on a pointer to an incomplete type}}
}
