// FLAGS: -std=c23
// C23 0b / 0B binary integer literals in expressions, suffixes, #if, enum, switch, static_assert.

#if 0b101010 != 42
#error "Expected 0b101010 == 42 in #if"
#endif

#if 0B11110000 != 0xF0
#error "Expected 0B11110000 == 0xF0 in #if"
#endif

enum Mask {
    M_LO = 0b00001111,
    M_HI = 0B11110000
};

static_assert(0b0 == 0);
static_assert(0b1 == 1);
static_assert((M_LO | M_HI) == 0xFF);

int main(void) {
    unsigned int u = 0b11111111u;
    unsigned long ul = 0B10000000000000000UL;
    unsigned long long ull = 0b11111111111111111111111111111111ULL;

    if (u != 255u) return 1;
    if (ul != 65536UL) return 2;
    if (ull != 0xFFFFFFFFULL) return 3;

    int hit = 0;
    switch (0b101) {
        case 0B0101:
            hit = 1;
            break;
        default:
            return 4;
    }
    return hit == 1 ? 0 : 5;
}
