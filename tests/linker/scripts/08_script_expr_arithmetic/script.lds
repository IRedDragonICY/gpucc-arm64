ENTRY(_start)
SECTIONS {
    . = 0x400000 + SIZEOF_HEADERS;
    .text : { *(.text*) }
    . = ALIGN(4096);
    .data : { *(.data*) }
    .bss : { *(.bss*) *(COMMON) }

    expr_arith = (10 + 20) * 3;
    expr_bits  = (0xF0 & 0x3C) | (1 << 8);
    expr_align = ALIGN(0x1003, 0x100);
    expr_def1  = DEFINED(anchor_sym) ? 111 : 222;
    expr_def0  = DEFINED(never_defined_sym_xyz) ? 111 : 333;
}
