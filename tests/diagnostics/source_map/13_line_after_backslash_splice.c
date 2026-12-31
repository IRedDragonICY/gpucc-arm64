// CATEGORY: source_map
#define SPLICED_ADD(a, b) \
    ((a) + \
     (b))

int spliced_fn(int x) {
    int y = SPLICED_ADD(x, \
                        1);
    return *y; // expected-error@9:12 {{indirection requires pointer|invalid type argument of unary '\*'}}
}
