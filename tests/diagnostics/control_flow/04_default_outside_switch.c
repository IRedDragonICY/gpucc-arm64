// CATEGORY: control_flow
void f(void) {
    default: ; // expected-error {{'default' label not within a switch|'default' statement not in switch}}
}
