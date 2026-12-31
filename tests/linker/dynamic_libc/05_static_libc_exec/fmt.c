#include <stdio.h>
#include <string.h>

int format_and_check(int v) {
    char buf[64];
    int n = snprintf(buf, sizeof(buf), "static_val=%d", v);
    if (n <= 0) return -1;
    return strcmp(buf, "static_val=2026") == 0 ? 0 : -2;
}
