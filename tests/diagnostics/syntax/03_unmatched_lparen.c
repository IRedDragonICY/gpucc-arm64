// CATEGORY: syntax
int f(int a { // expected-error {{expected ';', ',' or '\)'|expected '\)'}}
    return a;
}
