// CATEGORY: source_map
// expected-error@05_line_directive_number_only.c:901:12 {{indirection requires pointer|invalid type argument of unary '\*'}}
#line 900
int line_num_only(int v) {
    return *v;
}
