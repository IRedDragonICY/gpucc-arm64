// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
enum E : float { A }; // expected-error@:6-16 {{invalid.*underlying type|underlying type.*integer|non-integral type}}
