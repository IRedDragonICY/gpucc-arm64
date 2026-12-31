// CATEGORY: declarations
struct S {
    int a : 0; // expected-error {{zero width for bit-field 'a'|named bit-field 'a' has zero width}}
};
