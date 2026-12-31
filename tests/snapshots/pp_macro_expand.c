// MODE: pp
// CHECK-LABEL: int test_expand(void)
// CHECK: int var_42 = 42{{\s*}};
// CHECK: const char *s = "42"{{\s*}};
// CHECK-NOT: RAW_MACRO_SENTINEL

#define RAW_MACRO_SENTINEL 42
#define STR1(x) #x
#define STR(x) STR1(x)
#define CAT1(a, b) a ## b
#define CAT(a, b) CAT1(a, b)

int test_expand(void) {
    int CAT(var_, RAW_MACRO_SENTINEL) = RAW_MACRO_SENTINEL;
    const char *s = STR(RAW_MACRO_SENTINEL);
    return var_42 + (int)s[0];
}
