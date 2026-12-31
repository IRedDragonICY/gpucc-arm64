// FLAGS: -std=c99 -pedantic-errors
// Positive guard: valid C99 pointer conversions (void*, null constants, array decay, T*->const T*)

static int sample_cb(int v) {
    return v + 1;
}

int test_pointer_conversions(void *vp) {
    int arr[4] = { 10, 20, 30, 40 };

    /* Array-to-pointer decay and T* to const T* */
    int *ap = arr;
    const int *cap = ap;

    /* Implicit void* to/from object pointer */
    int *p = vp;
    void *vp2 = ap;
    (void)vp2;

    /* Null pointer constants 0 and (void*)0 to object and function pointers */
    int *np1 = 0;
    int *np2 = (void *)0;
    int (*fp1)(int) = 0;
    int (*fp2)(int) = (void *)0;
    fp1 = sample_cb;

    int res = cap[1] + fp1(3);
    if (p != np1 && p != np2 && fp2 == 0) {
        res += 1;
    }
    return res;
}
