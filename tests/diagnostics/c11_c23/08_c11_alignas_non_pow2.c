// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
_Alignas(3) int x; // expected-error@:1-12 {{not a (positive )?power of (2|two)}}
