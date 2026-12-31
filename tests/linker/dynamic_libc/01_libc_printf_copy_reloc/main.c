#include <stdio.h>
#include <stdlib.h>

extern int cmp_ints(const void *a, const void *b);

int main(void) {
    int *arr = (int *)malloc(6 * sizeof(int));
    if (!arr) return 1;
    int init[6] = { 42, -5, 19, 0, 100, 7 };
    for (int i = 0; i < 6; i++) arr[i] = init[i];
    qsort(arr, 6, sizeof(int), cmp_ints);
    if (arr[0] != -5 || arr[1] != 0 || arr[2] != 7 || arr[5] != 100) {
        free(arr);
        return 2;
    }
    printf("printf_ok=%d\n", arr[5]);
    fprintf(stdout, "stdout_ok=%d\n", arr[0]);
    fprintf(stderr, "stderr_ok=%d\n", arr[2]);
    fflush(stdout);
    fflush(stderr);
    free(arr);
    return 0;
}
