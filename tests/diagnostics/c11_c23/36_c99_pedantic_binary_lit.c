// CATEGORY: c11_c23
// FLAGS: -std=c99 -pedantic-errors
int x = 0b1010; // expected-error@:9 {{binary (constants|integer literals)}}
