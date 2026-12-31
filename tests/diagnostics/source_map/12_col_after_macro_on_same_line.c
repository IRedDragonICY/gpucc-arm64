// CATEGORY: source_map
#define BIG_LIT 123456789

int col_after_macro(int x) { return BIG_LIT + *x; } // expected-error@:47 {{indirection requires pointer|invalid type argument of unary '\*'}}
