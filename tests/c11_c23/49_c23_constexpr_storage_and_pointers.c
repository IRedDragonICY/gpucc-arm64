// FLAGS: -std=c23
// C23 constexpr storage classes (static constexpr) and implicit const qualification.

#if defined(__clang__) && __clang_major__ < 19
// Clang 18 does not yet implement C23 constexpr (added in Clang 19); GCC 13 and gpucc run full test.
int main(void) { return 0; }
#else

static constexpr int FILE_C = 123;

static int get_local_const(void) {
    static constexpr int BLK_C = 456;
    return BLK_C;
}

int main(void) {
    constexpr int C = 789;
    // constexpr objects are implicitly const-qualified
    if (_Generic(&C, const int *: 1, int *: 2, default: 0) != 1) return 1;
    if (_Generic(&FILE_C, const int *: 1, int *: 2, default: 0) != 1) return 2;

    static_assert(FILE_C == 123);
    static_assert(C == 789);
    if (get_local_const() != 456) return 3;
    return 0;
}

#endif
