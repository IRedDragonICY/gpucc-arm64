// CATEGORY: types
int add2(int a, int b);
int f(void) {
    return add2(1); // expected-error@:12-18 {{too few arguments}}
}
