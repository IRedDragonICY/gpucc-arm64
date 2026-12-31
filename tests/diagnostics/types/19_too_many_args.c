// CATEGORY: types
int add2(int a, int b);
int f(void) {
    return add2(1, 2, 3); // expected-error@:12-23 {{too many arguments}}
}
