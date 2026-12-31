// FLAGS: -std=c11
// Type-generic function dispatch macro via _Generic.

static int abs_i(int x) { return x < 0 ? -x : x; }
static long long abs_ll(long long x) { return x < 0 ? -x : x; }
static float abs_f(float x) { return x < 0.0f ? -x : x; }
static double abs_d(double x) { return x < 0.0 ? -x : x; }

#define MY_ABS(x) _Generic((x), \
    int: abs_i, \
    long long: abs_ll, \
    float: abs_f, \
    double: abs_d)(x)

int main(void) {
    int ri = MY_ABS(-42);
    long long rll = MY_ABS(-10000000000LL);
    float rf = MY_ABS(-3.5f);
    double rd = MY_ABS(-12.75);

    if (ri != 42) return 1;
    if (rll != 10000000000LL) return 2;
    if (rf != 3.5f) return 3;
    if (rd != 12.75) return 4;
    if (_Generic(MY_ABS(-1.0), double: 1, default: 0) != 1) return 5;
    if (_Generic(MY_ABS(-1.0f), float: 1, default: 0) != 1) return 6;
    return 0;
}
