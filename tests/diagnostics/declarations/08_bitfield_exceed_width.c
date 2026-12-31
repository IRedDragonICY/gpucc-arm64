// CATEGORY: declarations
struct S {
    int a : 65; // expected-error {{width of 'a' exceeds its type|width of bit-field 'a'.*exceeds}}
};
