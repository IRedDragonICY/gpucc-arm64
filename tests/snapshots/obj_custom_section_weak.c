// MODE: objdump
// CHECK-LABEL: Section Headers:
// CHECK-DAG: .my_custom_text
// CHECK-DAG: .my_custom_data
// CHECK-LABEL: Symbol table '.symtab'
// CHECK-DAG: {{WEAK.*weak_hook}}
// CHECK-DAG: {{GLOBAL.*custom_fn}}
// CHECK-LABEL: {{<custom_fn>:}}
// CHECK: {{retq?|ret}}

__attribute__((section(".my_custom_data")))
int custom_data_var = 123;

__attribute__((weak))
int weak_hook(int x) {
    return x * 2;
}

__attribute__((section(".my_custom_text")))
int custom_fn(int x) {
    return weak_hook(x) + custom_data_var;
}
