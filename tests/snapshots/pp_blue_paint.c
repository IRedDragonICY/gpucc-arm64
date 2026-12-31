// MODE: pp
// CHECK-LABEL: int test_bp(void)
// CHECK: int y = (self_var + 10){{\s*}};
// CHECK-NOT: UNEXPANDED_OTHER

#define self_var (self_var + 10)
#define UNEXPANDED_OTHER self_var

int test_bp(void) {
    int x = 1;
    int y = UNEXPANDED_OTHER;
    return x + y;
}
