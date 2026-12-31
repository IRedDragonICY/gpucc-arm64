// CATEGORY: types
struct S { int x; };
int f(struct S s) {
    return s.no_such_member; // expected-error@:13-14 {{has no member|no member named}}
}
