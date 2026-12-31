// CATEGORY: control_flow
void f(int x) {
    switch (x) {
    default:
        break;
    default: // expected-error@4|6 {{multiple default labels}}
        break;
    }
}
