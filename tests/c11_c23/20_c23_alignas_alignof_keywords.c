// FLAGS: -std=c23
// C23 keywords alignas and alignof without <stdalign.h>, including multiple alignas specifiers.

#include <stdint.h>

alignas(8) alignas(64) alignas(16) int g_multi = 42;

struct MultiAlign {
    char c;
    alignas(16) alignas(32) int v;
};

static_assert(alignof(struct MultiAlign) == 32);
static_assert(alignof(int) >= 4);

int main(void) {
    alignas(16) alignas(64) char local_buf[8] = {};
    if (((uintptr_t)&g_multi % 64) != 0) return 1;
    if (((uintptr_t)local_buf % 64) != 0) return 2;
    struct MultiAlign m = { 'k', 7 };
    if (((uintptr_t)&m.v % 32) != 0) return 3;
    if (g_multi + m.v != 49) return 4;
    return 0;
}
