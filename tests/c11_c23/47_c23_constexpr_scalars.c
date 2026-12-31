// FLAGS: -std=c23
// C23 constexpr scalar objects (file & block scope) in static_assert, array bounds, enum, switch, alignas.

#include <stdint.h>

#if defined(__clang__) && __clang_major__ < 19
// Clang 18 does not yet implement C23 constexpr (added in Clang 19); GCC 13 and gpucc run full test.
int main(void) { return 0; }
#else

constexpr int G_N = 16;
constexpr double G_PI = 3.25;
constexpr bool G_FLAG = true;
constexpr void *G_NP = nullptr;
constexpr int G_ALIGN = 32;

static_assert(G_N == 16);
static_assert(G_FLAG);

enum {
    E_VAL = G_N + 4
};
static_assert(E_VAL == 20);

struct BitStruct {
    unsigned int bits : G_N / 4;
};

int main(void) {
    constexpr int LOCAL_N = 8;
    int a[G_N];
    int b[LOCAL_N];
    alignas(G_ALIGN) int aligned_var = 0;

    if (sizeof(a) != 16 * sizeof(int)) return 1;
    if (sizeof(b) != 8 * sizeof(int)) return 2;
    if (G_PI != 3.25) return 3;
    if (G_NP != nullptr) return 4;
    if (((uintptr_t)&aligned_var % 32) != 0) return 5;

    int hit = 0;
    switch (LOCAL_N) {
        case LOCAL_N:
            hit = 1;
            break;
        default:
            hit = 2;
            break;
    }
    if (hit != 1) return 6;
    struct BitStruct bs = { 15 };
    if (bs.bits != 15) return 7;
    return 0;
}

#endif
