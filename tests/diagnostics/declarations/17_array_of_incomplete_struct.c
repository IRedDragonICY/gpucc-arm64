// CATEGORY: declarations
struct Inc;
void f(void) {
    struct Inc a[4]; // expected-error@:16-17 {{incomplete element type|array has incomplete element type}}
    (void)a;
}
