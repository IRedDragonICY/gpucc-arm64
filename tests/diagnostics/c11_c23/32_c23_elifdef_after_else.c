// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
#if 0
int skipped = 0;
#else
int ok = 1;
#elifdef FOO // expected-error@:1-2 {{#elifdef after #else}}
#endif
