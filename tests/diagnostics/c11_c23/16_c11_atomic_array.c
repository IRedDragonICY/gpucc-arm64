// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
_Atomic(int[4]) a; // expected-error@:1-16 {{_Atomic.*array|array.*_Atomic}}
