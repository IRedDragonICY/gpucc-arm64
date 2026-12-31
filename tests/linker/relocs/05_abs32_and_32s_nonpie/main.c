#include <string.h>

extern const char *msg_tbl[4];
extern int g_vals[4];
extern int lookup_val(int k);

int main(void) {
    if (strcmp(msg_tbl[0], "alpha") != 0) return 1;
    if (strcmp(msg_tbl[3], "delta") != 0) return 2;
    if (lookup_val(0) != 12) return 3;
    if (lookup_val(1) != 24) return 4;
    if (lookup_val(2) != 36) return 5;
    if (lookup_val(3) != 48) return 6;
    if (lookup_val(4) != 33) return 7;
    if (lookup_val(9) != -1) return 8;
    return 0;
}
