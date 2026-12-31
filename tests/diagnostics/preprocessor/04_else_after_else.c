// CATEGORY: preprocessor
#if 0
int a = 1;
#else
int b = 2;
#else // expected-error {{#else after #else}}
int c = 3;
#endif
