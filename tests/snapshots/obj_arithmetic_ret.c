// MODE: objdump
// CHECK: {{GLOBAL.*add_two}}
// CHECK: {{GLOBAL.*mul_sub}}
// CHECK-LABEL: {{<add_two>:}}
// CHECK: {{retq?|ret}}
// CHECK-LABEL: {{<mul_sub>:}}
// CHECK: {{imul}}
// CHECK: {{retq?|ret}}

int add_two(int a, int b) {
    return a + b;
}

int mul_sub(int a, int b, int c) {
    return a * b - c;
}
