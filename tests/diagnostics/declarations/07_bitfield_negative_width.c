// CATEGORY: declarations
struct S {
    int a : -1; // expected-error {{negative width in bit-field|bit-field 'a' has negative width}}
};
