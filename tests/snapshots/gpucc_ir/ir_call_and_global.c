// MODE: ir
// CHECK-LABEL: {{=== FUNC helper .* ===}}
// CHECK: IR_RET
// CHECK-LABEL: {{=== FUNC caller .* ===}}
// CHECK: IR_RET

static int g_bias = 5;

int helper(int x) {
    return x + g_bias;
}

int caller(int y) {
    return helper(y) * 3;
}
