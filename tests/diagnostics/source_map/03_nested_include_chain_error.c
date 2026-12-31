// CATEGORY: source_map
// expected-error@inner_err_hdr.h:5:14 {{invalid operands to binary}}
#include "inc/outer_hdr.h"

int nested_caller(double v) {
    return outer_helper(1) + inner_bad_mod(v);
}
