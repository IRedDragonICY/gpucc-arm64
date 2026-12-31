// CATEGORY: preprocessor
// expected-error@3|5 {{unterminated #ifdef|unterminated conditional directive}}
#ifdef UNDEFINED_MACRO_XYZ
int x = 1;
