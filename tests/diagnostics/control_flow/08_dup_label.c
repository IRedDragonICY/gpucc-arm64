// CATEGORY: control_flow
void f(void) {
lbl:
    ;
lbl: // expected-error {{duplicate label 'lbl'|redefinition of label 'lbl'}}
    ;
}
