// CATEGORY: source_map
int deep_indent_fn(int a) {
                            return *a; // expected-error@:36 {{indirection requires pointer|invalid type argument of unary '\*'}}
}
