/* C99 6.10.3.5: #undef (defined & undefined), redefinition object <-> function */
#undef NEVER_DEFINED_MACRO

#define M 10
static int v1(void) { return M; }

#define M 10 /* benign identical redefinition */
static int v2(void) { return M; }

#undef M
#ifdef M
#error "M should be undefined"
#endif

#define M(x) ((x) * 3)
static int v3(int k) { return M(k); }

#undef M
#define M 99
static int v4(void) { return M; }

int main(void) {
    if (v1() != 10) return 1;
    if (v2() != 10) return 2;
    if (v3(7) != 21) return 3;
    if (v4() != 99) return 4;
    return 0;
}
