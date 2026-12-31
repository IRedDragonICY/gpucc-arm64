// MODE: tokens
// CHECK: {{=== TU .* tokens=[0-9]+ unmatched_braces=0 ===}}

struct Outer {
    struct {
        int a;
        int b;
    } inner;
    int arr[4];
};

int eval_struct(struct Outer *o, int sel) {
    switch (sel) {
        case 0: { return o->inner.a; }
        case 1: { return o->inner.b; }
        default: { return o->arr[0]; }
    }
}
