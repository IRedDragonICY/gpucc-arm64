// CATEGORY: preprocessor
#define BAD_PASTE(x) ## x // expected-error {{'##' cannot appear at|either end of a macro expansion}}
int x = 0;
