// MODE: tokens
// CHECK: {{=== TU .* tokens=[0-9]+ unmatched_braces=0 ===}}

int square(int x) {
    if (x < 0) {
        return -x * -x;
    }
    return x * x;
}
