// FLAGS: -std=c11
// _Generic array-to-pointer decay, function-to-pointer decay, structs, unions, typedefs.

static int helper_fn(int a) { return a + 1; }
static double helper_fn2(double d) { return d * 2.0; }

typedef struct { int x; } TagA;
typedef struct { int x; } TagB;
typedef int MyInt;

int main(void) {
    int arr[4] = {1, 2, 3, 4};
    const char carr[5] = "test";

    // Array-to-pointer decay
    if (_Generic(arr, int *: 1, default: 0) != 1) return 1;
    if (_Generic(carr, const char *: 1, char *: 2, default: 0) != 1) return 2;
    if (_Generic("hello", char *: 1, const char *: 2, default: 0) != 1) return 3;

    // Function-to-pointer decay
    if (_Generic(helper_fn, int (*)(int): 1, double (*)(double): 2, default: 0) != 1) return 4;
    if (_Generic(helper_fn2, int (*)(int): 1, double (*)(double): 2, default: 0) != 2) return 5;

    // Distinct struct types and typedef compatibility
    TagA a = { 5 };
    TagB b = { 6 };
    MyInt mi = 7;
    if (_Generic(a, TagA: 1, TagB: 2, default: 0) != 1) return 6;
    if (_Generic(b, TagA: 1, TagB: 2, default: 0) != 2) return 7;
    if (_Generic(mi, int: 1, default: 0) != 1) return 8;
    return 0;
}
