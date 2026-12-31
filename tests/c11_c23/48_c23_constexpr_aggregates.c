// FLAGS: -std=c23
// C23 constexpr structs and arrays (file & block scope, designated init, member/element access).

#if defined(__clang__) && __clang_major__ < 19
// Clang 18 does not yet implement C23 constexpr (added in Clang 19); GCC 13 and gpucc run full test.
int main(void) { return 0; }
#else

struct Pt {
    int x;
    int y;
};

struct Rect {
    struct Pt tl;
    struct Pt br;
};

constexpr struct Pt G_P = { 3, 4 };
constexpr int G_ARR[3] = { 10, 20, 30 };
constexpr struct Rect G_RECT = { .tl = { 1, 2 }, .br = { 11, 22 } };

int main(void) {
    constexpr struct Pt P = { 3, 4 };
    constexpr int ARR[3] = { 10, 20, 30 };

    if (G_P.x + G_P.y != 7) return 1;
    if (G_ARR[0] != 10 || G_ARR[1] != 20 || G_ARR[2] != 30) return 2;
    if (G_RECT.br.x - G_RECT.tl.x != 10 || G_RECT.br.y - G_RECT.tl.y != 20) return 3;

    if (P.x + P.y != 7) return 4;
    if (ARR[1] != 20) return 5;

    // Address of constexpr object is a const pointer
    const struct Pt *pp = &P;
    const int *pa = &ARR[1];
    if (pp->x != 3 || pp->y != 4 || *pa != 20) return 6;
    return 0;
}

#endif
