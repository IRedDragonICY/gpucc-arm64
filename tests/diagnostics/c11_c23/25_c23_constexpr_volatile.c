// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
constexpr volatile int x = 1; // expected-error@:1|24 {{invalid qualifiers for.*constexpr|volatile.*constexpr|unknown type name 'constexpr'}}
