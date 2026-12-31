// MODE: objdump
// CHECK-LABEL: Section Headers:
// CHECK-DAG: .text
// CHECK-DAG: .data
// CHECK-DAG: .rodata
// CHECK-DAG: .bss
// CHECK-LABEL: Symbol table '.symtab'
// CHECK-DAG: {{LOCAL.*internal_helper}}
// CHECK-DAG: {{GLOBAL.*exported_func}}
// CHECK-DAG: {{GLOBAL.*g_init_val}}
// CHECK-DAG: {{GLOBAL.*g_zero_val}}
// CHECK-LABEL: {{<exported_func>:}}
// CHECK: {{retq?|ret}}

const char g_banner[] = "gpucc_snapshot_rodata";
int g_init_val = 42;
int g_zero_val = 0;

static int internal_helper(int x) {
    return x + 1;
}

int exported_func(int a) {
    return internal_helper(a) + g_init_val + g_zero_val + (int)g_banner[0];
}
