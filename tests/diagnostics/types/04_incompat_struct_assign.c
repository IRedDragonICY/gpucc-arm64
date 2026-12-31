// CATEGORY: types
struct A { int x; };
struct B { int x; };
void f(void) {
    struct A a = {1};
    struct B b = {2};
    a = b; // expected-error {{incompatible types when assigning|assigning to 'struct A' from incompatible type 'struct B'}}
}
