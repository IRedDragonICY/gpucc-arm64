// MODE: pp
// CHECK-LABEL: int test_cond(void)
// CHECK: int chosen_branch = 777;
// CHECK-NOT: dead_branch_alpha
// CHECK-NOT: dead_branch_beta

#define FEATURE_LEVEL 2

int test_cond(void) {
#if FEATURE_LEVEL == 1
    int dead_branch_alpha = 111;
    return dead_branch_alpha;
#elif FEATURE_LEVEL == 2
    int chosen_branch = 777;
    return chosen_branch;
#else
    int dead_branch_beta = 999;
    return dead_branch_beta;
#endif
}
