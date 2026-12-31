// FLAGS: -std=c99 -pedantic-errors
// Positive guard: valid C99 lvalues, tentative definitions, compatible redeclarations

struct Pair {
    int x;
    int y;
};

int g_tentative;
int g_tentative = 5;

int compat_fn(int, double);
int compat_fn(int a, double b) {
    return a + (int)b;
}

void valid_void_return(int flag) {
    if (flag) {
        return;
    }
    return;
}

int test_c99_lvalues(int i) {
    int a[4] = { 1, 2, 3, 4 };
    int *p = &a[0];
    int *elem_ptr = &(a[i & 3]);
    int *deref_addr = &(*p);

    struct Pair tmp = ((struct Pair){ 1, 2 });
    ((struct Pair){ 1, 2 }).x = 2;

    valid_void_return(i);
    return *elem_ptr + *deref_addr + tmp.y + g_tentative + compat_fn(1, 2.5);
}
