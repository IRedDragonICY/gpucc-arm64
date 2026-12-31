// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
struct S {
    _Alignas(8) int b : 3; // expected-error@:5-22 {{bit-?field}}
};
