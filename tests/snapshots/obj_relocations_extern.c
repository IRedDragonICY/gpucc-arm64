// MODE: objdump
// CHECK: {{R_X86_64_(PLT32|PC32).*extern_callee}}
// CHECK: {{UND.*extern_callee}}
// CHECK: {{<call_wrapper>:}}
// CHECK: {{callq?|call}}
// CHECK: {{retq?|ret}}

extern int extern_callee(int x);
extern int extern_global;

int call_wrapper(int a) {
    return extern_callee(a + extern_global);
}
