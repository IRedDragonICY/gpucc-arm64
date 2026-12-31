ENTRY(custom_entry)
SECTIONS {
    . = 0x400000 + SIZEOF_HEADERS;
    _stext = .;
    .text : ALIGN(16) {
        *(.text*)
    }
    _etext = .;
    . = ALIGN(4096);
    _srodata = .;
    .rodata : {
        *(.rodata*)
    }
    . = ALIGN(4096);
    _sdata = .;
    .data : {
        *(.data*)
    }
    _edata = .;
    . = ALIGN(16);
    __bss_start = .;
    .bss : {
        *(.bss*)
        *(COMMON)
    }
    _end = .;
}
