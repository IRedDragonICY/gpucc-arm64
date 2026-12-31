ENTRY(_start)
SECTIONS {
    . = 0x400000 + SIZEOF_HEADERS;
    .text : { *(.text*) }
    . = ALIGN(4096);
    .rodata : {
        *(.rodata*)
        . = ALIGN(8);
        __start_ksymtab = .;
        KEEP(*(SORT(___ksymtab+*)))
        __stop_ksymtab = .;
    }
    . = ALIGN(4096);
    .data : { *(.data*) }
    .bss : { *(.bss*) *(COMMON) }
}
