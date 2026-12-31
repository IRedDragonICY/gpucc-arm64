// CATEGORY: control_flow
void f(void) {
    continue; // expected-error {{continue statement not within a loop|'continue' statement not in loop}}
}
