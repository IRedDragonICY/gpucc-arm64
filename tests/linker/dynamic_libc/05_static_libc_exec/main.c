#include <stdlib.h>

extern int format_and_check(int v);

int main(void) {
    int *p = (int *)malloc(16 * sizeof(int));
    if (!p) return 1;
    p[0] = 2026;
    int rc = format_and_check(p[0]);
    free(p);
    return rc == 0 ? 0 : 2;
}
