// CATEGORY: control_flow
void f(int x) {
    switch (x) {
    case 1:
        break;
    case 1: // expected-error {{duplicate case value}}
        break;
    }
}
