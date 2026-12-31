// CATEGORY: preprocessor
#if 1 + * 2 // expected-error {{expected|no right operand|invalid token|operator .* has no}}
int x = 1;
#endif
