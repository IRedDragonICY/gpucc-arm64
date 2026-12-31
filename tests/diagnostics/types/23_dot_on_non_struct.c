// CATEGORY: types
int f(int x) {
    return x.field; // expected-error@:13-14 {{request for member|member reference base type 'int' is not a structure or union}}
}
