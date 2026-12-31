ENTRY(_start)
SECTIONS {
    . = 0x400000 + SIZEOF_HEADERS;
    .text : { *(.text*) }
    . = ALIGN(4096);
    .rodata : { *(.rodata*) }
    . = ALIGN(4096);
    .data : { *(.data*) }
    .bss : { *(.bss*) *(COMMON) }
    PROVIDE(opt_sym_undef = 0x1234);
    PROVIDE(opt_sym_def = 0x9999);
}
