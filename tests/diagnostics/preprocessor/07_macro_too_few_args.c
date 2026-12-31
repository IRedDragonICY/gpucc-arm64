// CATEGORY: preprocessor
#define ADD(a, b) ((a) + (b))
int f(void) {
    return ADD(1); // expected-error {{requires 2 arguments|too few arguments}}
}
