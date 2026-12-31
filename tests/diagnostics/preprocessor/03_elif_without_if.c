// CATEGORY: preprocessor
#elif 1 // expected-error {{#elif without #if}}
int x = 1;
#endif
