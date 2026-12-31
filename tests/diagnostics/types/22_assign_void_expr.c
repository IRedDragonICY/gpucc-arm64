// CATEGORY: types
void vfn(void);
void f(void) {
    int x = vfn(); // expected-error@:9-16 {{void value not ignored|initializing 'int' with an expression of incompatible type 'void'}}
    (void)x;
}
