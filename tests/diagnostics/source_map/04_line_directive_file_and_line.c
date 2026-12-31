// CATEGORY: source_map
// expected-error@generated_parser.y:402:12 {{indirection requires pointer|invalid type argument of unary '\*'}}
#line 400 "generated_parser.y"
int parser_action(int tok) {
    int y = tok + 1;
    return *y;
}
