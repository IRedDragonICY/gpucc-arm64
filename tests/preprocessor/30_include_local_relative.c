/* C99 6.10.2: Local #include with nested relative #include and include guards */
#include "inc/hdr_a.h"
#include "inc/guarded.h"
#include "inc/guarded.h"

int main(void) {
    if (HDR_B_VAL != 300) return 1;
    if (HDR_A_VAL != 342) return 2;
    if (guarded_var != 77) return 3;
    if (GUARDED_COUNT != 1) return 4;
    return 0;
}
