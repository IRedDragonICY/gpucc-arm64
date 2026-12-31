// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
_Static_assert(0, "bad math"); // expected-error@:1-16 {{static assertion failed.*bad math}}
