// CATEGORY: declarations
struct S {
    float f : 4; // expected-error {{bit-field 'f' has invalid type|bit-field 'f' has non-integral type}}
};
