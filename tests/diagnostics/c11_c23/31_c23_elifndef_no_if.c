// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
#elifndef FOO // expected-error@:1-2 {{#elifndef without #if}}
int ok = 0;
