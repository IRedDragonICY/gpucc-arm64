// CATEGORY: control_flow
void f(void) {
    goto missing_label; // expected-error {{label 'missing_label' used but not defined|use of undeclared label 'missing_label'}}
}
