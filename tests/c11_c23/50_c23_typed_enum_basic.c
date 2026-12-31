// FLAGS: -std=c23
// C23 fixed-underlying-type enums: unsigned char, signed char, short, long long, unsigned long long, bool.

enum Small : unsigned char {
    S0 = 0,
    S1 = 255
};

enum SignedSmall : signed char {
    NEG = -128,
    ZERO = 0,
    POS = 127
};

enum Mid : short {
    M_LO = -1000,
    M_HI = 1000
};

enum Big : long long {
    B_NEG = -(1LL << 40),
    B_POS = (1LL << 40)
};

enum UBig : unsigned long long {
    UB_HI = (1ULL << 60)
};

enum Flag : bool {
    F0 = false,
    F1 = true
};

static_assert(sizeof(enum Small) == 1);
static_assert(sizeof(enum SignedSmall) == 1);
static_assert(sizeof(enum Mid) == sizeof(short));
static_assert(sizeof(enum Big) == 8);
static_assert(sizeof(enum UBig) == 8);
static_assert(sizeof(enum Flag) == 1);

int main(void) {
    enum Small s = S1;
    enum SignedSmall ss = NEG;
    enum Mid m = M_LO;
    enum Big b = B_POS;
    enum UBig ub = UB_HI;
    enum Flag f = F1;

    if (s != 255) return 1;
    if (ss != -128) return 2;
    if (m != -1000) return 3;
    if (b != (1LL << 40)) return 4;
    if (ub != (1ULL << 60)) return 5;
    if (f != true) return 6;
    return 0;
}
