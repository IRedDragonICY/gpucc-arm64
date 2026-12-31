// CATEGORY: types
struct Incomplete;
unsigned long f(void) {
    return sizeof(struct Incomplete); // expected-error {{invalid application of 'sizeof' to (?:an )?incomplete type}}
}
