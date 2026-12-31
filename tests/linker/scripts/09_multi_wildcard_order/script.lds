ENTRY(_start)
SECTIONS {
    . = 0x400000 + SIZEOF_HEADERS;
    .text : { *(.text*) }
    . = ALIGN(4096);
    .rodata : {
        *(.rodata*)
        . = ALIGN(4);
        __init_tab_start = .;
        KEEP(*(.init.first))
        KEEP(*(.init.mid*))
        KEEP(*(.init.last))
        __init_tab_end = .;
    }
    . = ALIGN(4096);
    .data : { *(.data*) }
    .bss : { *(.bss*) *(COMMON) }
}
