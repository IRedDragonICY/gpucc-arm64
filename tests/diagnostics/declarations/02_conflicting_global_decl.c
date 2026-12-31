// CATEGORY: declarations
extern int g;
extern double g; // expected-error {{conflicting types for 'g'|redeclaration of 'g' with a different type}}
