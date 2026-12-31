// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
static_assert(1 == 2); // expected-error@:1-15 {{static assertion failed}}
