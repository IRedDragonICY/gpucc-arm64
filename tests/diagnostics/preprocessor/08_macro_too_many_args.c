// CATEGORY: preprocessor
#define ADD(a, b) ((a) + (b))
int f(void) {
    return ADD(1, 2, 3); // expected-error {{passed 3 arguments|too many arguments}}
}
