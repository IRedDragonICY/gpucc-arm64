// CATEGORY: c11_c23
// FLAGS: -std=c11 -pedantic-errors
void f(void) {
    _Thread_local int x = 1; // expected-error@:5-23 {{non-static|static.*extern|global storage|function-scope.*_Thread_local|block-scope}}
    (void)x;
}
