// CATEGORY: types
struct A { int x; };
int f(struct A a) {
    return a; // expected-error {{incompatible types when returning|returning 'struct A' from a function with incompatible result type 'int'}}
}
