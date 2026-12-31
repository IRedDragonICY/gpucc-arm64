// CATEGORY: types
int f(void) {
    return (int)sizeof(void); // expected-error@:17-24 {{invalid application of 'sizeof' to a void type|invalid application of 'sizeof' to incomplete type}}
}
