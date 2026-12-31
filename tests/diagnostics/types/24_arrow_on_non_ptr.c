// CATEGORY: types
struct S { int x; };
int f(struct S s) {
    return s->x; // expected-error@:13-15 {{invalid type argument of '->'|member reference type 'struct S' is not a pointer}}
}
