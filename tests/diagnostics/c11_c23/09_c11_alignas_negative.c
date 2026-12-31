// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
_Alignas(-4) int x; // expected-error@:1-13 {{not a power of (2|two)|alignment.*negative|not a positive power}}
