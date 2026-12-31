// CATEGORY: c11_c23
// FLAGS: -std=c99 -pedantic-errors
int x = {}; // expected-error@:9 {{empty (scalar )?initializer|ISO C forbids empty initializer}}
