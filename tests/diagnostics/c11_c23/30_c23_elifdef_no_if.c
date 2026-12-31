// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
#elifdef FOO // expected-error@:1-2 {{#elifdef without #if}}
int ok = 0;
