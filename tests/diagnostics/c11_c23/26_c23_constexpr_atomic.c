// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
constexpr _Atomic int x = 1; // expected-error@:1|23 {{invalid qualifiers for.*constexpr|_Atomic.*constexpr|unknown type name 'constexpr'}}
