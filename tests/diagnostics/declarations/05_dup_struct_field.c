// CATEGORY: declarations
struct S {
    int x;
    int x; // expected-error {{duplicate member 'x'}}
};
