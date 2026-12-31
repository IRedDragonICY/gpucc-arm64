// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
// expected-error@+1:9-14 {{digit separator|missing terminating}}
int x = 123';
