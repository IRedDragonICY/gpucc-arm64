// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
int x = 0x'1; // expected-error@:9-13 {{digit separator|invalid suffix|missing terminating}}
