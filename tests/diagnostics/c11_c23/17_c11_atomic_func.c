// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
_Atomic(int(int)) f; // expected-error@:1-18 {{_Atomic.*function|function.*_Atomic}}
