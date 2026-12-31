// FLAGS: -std=c23
// typeof generic SWAP macro, array preservation, and VLA typeof evaluation.

#include <stddef.h>

#define SWAP(a, b) do { \
    typeof_unqual(a) _tmp = (a); \
    (a) = (b); \
    (b) = _tmp; \
} while (0)

struct Vec {
    int x, y;
};

int main(void) {
    int a = 10, b = 20;
    SWAP(a, b);
    if (a != 20 || b != 10) return 1;

    double d1 = 1.5, d2 = 2.5;
    SWAP(d1, d2);
    if (d1 != 2.5 || d2 != 1.5) return 2;

    struct Vec v1 = { 1, 2 }, v2 = { 3, 4 };
    SWAP(v1, v2);
    if (v1.x != 3 || v1.y != 4 || v2.x != 1 || v2.y != 2) return 3;

    // typeof preserves array type (does not decay)
    int arr[5] = { 1, 2, 3, 4, 5 };
    typeof(arr) arr2 = { 5, 4, 3, 2, 1 };
    if (sizeof(arr2) != 5 * sizeof(int) || arr2[0] != 5 || arr2[4] != 1) return 4;

    // typeof on VLA preserves runtime length
    int n = 6;
    int vla[n];
    typeof(vla) vla2;
    if (sizeof(vla2) != (size_t)n * sizeof(int)) return 5;
    vla2[5] = 77;
    if (vla2[5] != 77) return 6;
    return 0;
}
