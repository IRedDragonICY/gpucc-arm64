// CATEGORY: c11_c23
// FLAGS: -std=c2x -pedantic-errors
enum E2 : unsigned char { B = -200 }; // expected-error@:27-34 {{outside the range|not representable}}
