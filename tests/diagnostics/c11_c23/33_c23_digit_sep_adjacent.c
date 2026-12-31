// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
int x = 1''2; // expected-error@:9-13 {{adjacent digit separators|digit separator|empty character constant|expected ';'}}
