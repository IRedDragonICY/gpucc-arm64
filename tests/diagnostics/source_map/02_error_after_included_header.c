// CATEGORY: source_map
#include "inc/valid_50line_hdr.h"

int main_after_header(int x) {
    HdrPoint p = { HDR_CONST_A, HDR_CONST_B };
    int s = hdr_point_sum(p);
    return s + *x; // expected-error@:16 {{indirection requires pointer|invalid type argument of unary '\*'}}
}
