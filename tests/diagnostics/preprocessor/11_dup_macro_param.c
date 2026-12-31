// CATEGORY: preprocessor
#define DUP_PARAM(a, a) ((a) + 1) // expected-error {{duplicate macro parameter}}
int x = 0;
