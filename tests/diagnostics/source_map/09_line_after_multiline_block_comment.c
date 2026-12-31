// CATEGORY: source_map
/*
 * Multi-line block comment line 1
 * Multi-line block comment line 2
 * Multi-line block comment line 3
 * Multi-line block comment line 4
 * Multi-line block comment line 5
 * Multi-line block comment line 6
 * Multi-line block comment line 7
 * Multi-line block comment line 8
 * Multi-line block comment line 9
 * Multi-line block comment line 10
 * Multi-line block comment line 11
 * Multi-line block comment line 12
 * Multi-line block comment line 13
 * Multi-line block comment line 14
 * Multi-line block comment line 15
 * Multi-line block comment line 16
 */
int after_multiline_comment(int x) {
    return *x; // expected-error@21:12 {{indirection requires pointer|invalid type argument of unary '\*'}}
}
