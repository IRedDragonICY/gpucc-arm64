// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
enum E : unsigned char { A = 300 }; // expected-error@:26-34 {{outside the range|not representable}}
