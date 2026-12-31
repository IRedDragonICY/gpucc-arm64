// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
void f(_Thread_local int x) { // expected-error@:8-27 {{storage class|parameter|_Thread_local}}
    (void)x;
}
