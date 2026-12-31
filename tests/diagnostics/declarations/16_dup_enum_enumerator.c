// CATEGORY: declarations
enum E {
    E_A = 1,
    E_A = 2 // expected-error@:5 {{redeclaration of enumerator|redefinition of enumerator}}
};
