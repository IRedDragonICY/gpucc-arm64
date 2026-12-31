// MODE: ir
// CHECK-LABEL: {{=== FUNC clamp_val .* ===}}
// CHECK: IR_RET

int clamp_val(int x, int lo, int hi) {
    if (x < lo) return lo;
    if (x > hi) return hi;
    return x;
}
