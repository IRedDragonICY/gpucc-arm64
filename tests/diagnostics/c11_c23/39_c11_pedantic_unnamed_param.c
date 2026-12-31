// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
int f(int) { return 0; } // expected-error@:7-10 {{parameter name omitted|omitting (the )?parameter names?}}
