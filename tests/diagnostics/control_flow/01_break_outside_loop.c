// CATEGORY: control_flow
void f(void) {
    break; // expected-error {{break statement not within loop or switch|'break' statement not in loop or switch}}
}
