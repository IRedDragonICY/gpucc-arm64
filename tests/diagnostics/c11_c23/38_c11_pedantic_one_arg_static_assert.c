// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
_Static_assert(1); // expected-error@:1|17 {{omitting the string in '_Static_assert'|'_Static_assert' with no message|static_assert.*(without|no) message}}
