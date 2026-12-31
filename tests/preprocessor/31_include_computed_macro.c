/* C99 6.10.2: Computed #include via object-like and function-like macros */
#define MACRO_HDR "inc/computed_inc.h"
#include MACRO_HDR

#define MK_HDR(name) "inc/" #name ".h"
/* Note: computed #include requires single header-name token, so use object macro */
#define HDR_A_PATH "inc/hdr_a.h"
#include HDR_A_PATH

int main(void) {
    if (COMPUTED_HDR_MAGIC != 1337) return 1;
    if (computed_add(63) != 1400) return 2;
    if (HDR_A_VAL != 342) return 3;
    return 0;
}
