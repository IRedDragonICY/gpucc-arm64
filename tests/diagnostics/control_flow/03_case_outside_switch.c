// CATEGORY: control_flow
void f(void) {
    case 1: ; // expected-error {{case label not within a switch|'case' statement not in switch}}
}
