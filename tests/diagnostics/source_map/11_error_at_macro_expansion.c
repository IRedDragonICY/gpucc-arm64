// CATEGORY: source_map
#define BAD_OP(v) ((v) % 2.0)

int macro_err_fn(int a) {
    return BAD_OP(a); // expected-error@2|5 {{invalid operands to binary}}
}
