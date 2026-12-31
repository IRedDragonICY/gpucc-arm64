// CATEGORY: source_map
// expected-error@bad_type_hdr.h:6:12 {{indirection requires pointer|invalid type argument of unary '\*'}}
#include "inc/bad_type_hdr.h"

int main_entry(void) {
    return bad_hdr_deref(1);
}
