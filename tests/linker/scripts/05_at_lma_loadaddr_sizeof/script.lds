ENTRY(_start)
SECTIONS {
    . = 0x400000 + SIZEOF_HEADERS;
    .text : { *(.text*) }
    . = ALIGN(4096);
    .rodata : { *(.rodata*) }
    . = ALIGN(4096);
    __abs_after_rodata = ABSOLUTE(.);
    __data_lma_target = ALIGN(ADDR(.rodata) + SIZEOF(.rodata), 4096);
    . = 0x600000;
    .data : AT(__data_lma_target) {
        *(.data*)
    }
    __data_vma = ADDR(.data);
    __data_lma = LOADADDR(.data);
    __data_size = SIZEOF(.data);
    .bss : { *(.bss*) *(COMMON) }
}
