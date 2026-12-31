// MODE: ir
// CHECK-LABEL: {{=== FUNC add_nums .* ===}}
// CHECK: IR_RET

int add_nums(int a, int b) {
    int c = a + b;
    return c * 2;
}
