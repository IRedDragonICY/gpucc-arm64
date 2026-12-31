// CATEGORY: syntax
void f(void) {
    else {} // expected-error {{expected expression|'else' without a previous 'if'}}
}
