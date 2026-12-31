// MODE: tokens
// CHECK: {{=== TU .* tokens=[0-9]+ unmatched_braces=0 ===}}

unsigned long long lit_ops(unsigned long long a, unsigned long long b) {
    const char *s = "hello\nworld";
    unsigned long long h = 0x1234ULL;
    double d = 3.14159;
    return (a << 2) + (b >> 1) + h + (unsigned long long)d + (unsigned long long)s[0];
}
