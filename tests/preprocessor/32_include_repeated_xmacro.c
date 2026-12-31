/* C99 6.10.2: Repeated #include (X-macro pattern) */
enum Items {
#define X(name, val) name = val,
#include "inc/xtable.h"
#undef X
    ITEM_SENTINEL = 0
};

static const int item_vals[] = {
#define X(name, val) val,
#include "inc/xtable.h"
#undef X
};

int main(void) {
    int sum = item_vals[0] + item_vals[1] + item_vals[2];
    if (ITEM_A != 10 || ITEM_B != 25 || ITEM_C != 65) return 1;
    if (sum != 100) return 2;
    return 0;
}
