// MODE: pp
// CHECK-LABEL: int test_va(void)
// CHECK: int a = helper(1, 2, 3){{\s*}};
// CHECK-NEXT: const char *t = "1, 2, 3"{{\s*}};
// CHECK-NOT: FWD_CALL

#define FWD_CALL(fn, ...) fn(__VA_ARGS__)
#define STR_VA(...) #__VA_ARGS__

int helper(int a, int b, int c);

int test_va(void) {
    int a = FWD_CALL(helper, 1, 2, 3);
    const char *t = STR_VA(1, 2, 3);
    return a + (int)t[0];
}
