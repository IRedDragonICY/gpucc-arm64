// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
_Alignas(1) int x; // expected-error@:1|17 {{cannot reduce alignment|reduces alignment|less than (minimum|required) alignment}}
