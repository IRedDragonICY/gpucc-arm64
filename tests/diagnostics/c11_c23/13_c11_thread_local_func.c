// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
_Thread_local int f(void); // expected-error@:1-19 {{function|_Thread_local}}
