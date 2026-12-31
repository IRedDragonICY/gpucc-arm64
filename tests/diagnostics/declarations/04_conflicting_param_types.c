// CATEGORY: declarations
int f(int x);
int f(double x) { // expected-error {{conflicting types for 'f'}}
    return (int)x;
}
