// CATEGORY: source_map
// expected-error@pp_err_hdr.h:5:1-2 {{header fail|#error}}
#include "inc/pp_err_hdr.h"

int after_pp_hdr = 0;
