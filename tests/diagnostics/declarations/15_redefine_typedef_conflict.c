// CATEGORY: declarations
typedef int my_t;
typedef double my_t; // expected-error@:16 {{conflicting types|typedef redefinition with different types}}
