// CATEGORY: source_map
int inline_comment_col(int a) { return /* inline comment here */ *a; } // expected-error@:66 {{indirection requires pointer|invalid type argument of unary '\*'}}
